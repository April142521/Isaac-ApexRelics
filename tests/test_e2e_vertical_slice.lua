-- End-to-end vertical-slice integration suite booting real main.lua across
-- all 6 Phase 1 characters under both REPENTOGON 1.0.12e and Repentance+.

local T = require("tests.mock_isaac")

local MODULES_TO_CLEAR = {
    "main",
    "scripts.core.compat",
    "scripts.core.registry",
    "scripts.core.save_manager",
    "scripts.core.base_stats",
    "scripts.core.pool_manager",
    "scripts.core.altar_manager",
    "scripts.core.q5_vfx",
    "scripts.core.eid_integration",
    "scripts.core.mcm_config",
    "scripts.core.utils",
    "scripts.items.normal.01_isaac",
    "scripts.items.normal.02_magdalene",
    "scripts.items.normal.03_cain",
    "scripts.items.normal.04_judas",
    "scripts.items.normal.05_bluebaby",
    "scripts.items.normal.06_eve",
    "scripts.items.normal.07_samson",
    "scripts.items.normal.08_azazel",
    "scripts.items.normal.09_lazarus",
    "scripts.items.normal.10_eden",
    "scripts.items.normal.11_lost",
    "scripts.items.normal.12_lilith",
    "scripts.items.normal.13_keeper",
    "scripts.items.normal.14_apollyon",
    "scripts.items.normal.15_forgotten",
    "scripts.items.normal.16_bethany",
    "scripts.items.normal.17_jacob_esau",
    "scripts.items.tainted.18_t_isaac",
    "scripts.items.tainted.19_t_magdalene",
    "scripts.items.tainted.20_t_cain",
    "scripts.items.tainted.21_t_judas",
    "scripts.items.tainted.22_t_bluebaby",
    "scripts.items.tainted.23_t_eve",
    "scripts.items.tainted.24_t_samson",
    "scripts.items.tainted.25_t_azazel",
    "scripts.items.tainted.26_t_lazarus",
    "scripts.items.tainted.27_t_eden",
    "scripts.items.tainted.28_t_lost",
    "scripts.items.tainted.29_t_lilith",
    "scripts.items.tainted.30_t_keeper",
    "scripts.items.tainted.31_t_apollyon",
    "scripts.items.tainted.32_t_forgotten",
    "scripts.items.tainted.33_t_bethany",
    "scripts.items.tainted.34_t_jacob",
}

local PHASE1_CASES = {
    {
        key = "isaac",
        playerTypeName = "PLAYER_ISAAC",
        rarePoolName = "POOL_SECRET",
        momBossId = 6,
    },
    {
        key = "magdalene",
        playerTypeName = "PLAYER_MAGDALENE",
        rarePoolName = "POOL_ANGEL",
        momBossId = 6,
    },
    {
        key = "lost",
        playerTypeName = "PLAYER_THELOST",
        rarePoolName = "POOL_ANGEL",
        momBossId = 89,
    },
    {
        key = "t_isaac",
        playerTypeName = "PLAYER_ISAAC_B",
        rarePoolName = "POOL_SECRET",
        momBossId = 6,
    },
    {
        key = "t_cain",
        playerTypeName = "PLAYER_CAIN_B",
        rarePoolName = "POOL_SECRET",
        momBossId = 89,
    },
    {
        key = "t_lost",
        playerTypeName = "PLAYER_THELOST_B",
        rarePoolName = "POOL_ANGEL",
        momBossId = 89,
    },
}

local function clearModules()
    for _, name in ipairs(MODULES_TO_CLEAR) do
        package.loaded[name] = nil
    end
    _G.ApexRelics = nil
    _G.EID = nil
    _G.ModConfigMenu = nil
end

local function resetAndBoot(savedJson)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    if savedJson ~= nil then
        Isaac.SaveModData({ Name = "Apex Relics" }, savedJson)
    end
    local ok, err = pcall(require, "main")
    assert(ok, "Expected real main.lua boot to succeed: " .. tostring(err))
    assert(ApexRelics ~= nil and ApexRelics.RepentogonLoaded == true, "Expected ApexRelics loaded with REPENTOGON")
    return ApexRelics
end

local function findAscendingSeed(poolType, preset, startSeed)
    local PoolManager = require("scripts.core.pool_manager")
    local chance = PoolManager.GetPoolChance(poolType, preset or "standard")
    assert(chance > 0, "Expected positive ascension chance for pool " .. tostring(poolType))
    for seed = startSeed or 100, (startSeed or 100) + 5000 do
        local rng = RNG()
        rng:SetSeed(seed, 35)
        if rng:RandomFloat() < chance then
            return seed
        end
    end
    error("Failed to locate ascending pedestal seed for pool " .. tostring(poolType))
end

local function setupMomBossRoom(bossId)
    local level = Game():GetLevel()
    local room = Game():GetRoom()
    level:SetStage(LevelStage.STAGE3_2, StageType.STAGETYPE_ORIGINAL)
    room:SetType(RoomType.ROOM_BOSS)
    room:SetBossID(bossId or 6)
    room:SetClear(false)
    T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
end

local function findSpawnedAltars()
    local altars = {}
    for _, pickup in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)) do
        local data = pickup:GetData()
        if data and data.ApexIsAltar == true then
            altars[#altars + 1] = pickup
        end
    end
    return altars
end

local function countSfx(sfxId)
    local total = 0
    for _, entry in ipairs(T.GetSfxPlayed()) do
        if entry.id == sfxId then
            total = total + 1
        end
    end
    return total
end

local function exerciseCoreEffect(case, player)
    local SaveManager = ApexRelics.Ctx.SaveManager
    local Compat = ApexRelics.Ctx.Compat
    local room = Game():GetRoom()

    if case.key == "isaac" then
        MockIsaac.RegisterCollectibleConfig(101, { Type = ItemType.ITEM_PASSIVE, Quality = 3, Name = "Test Q3" })
        MockIsaac.RegisterCollectibleConfig(102, { Type = ItemType.ITEM_PASSIVE, Quality = 0, Name = "Test Q0" })
        MockIsaac.RegisterCollectibleConfig(103, { Type = ItemType.ITEM_PASSIVE, Quality = 2, Name = "Test Q2" })
        MockIsaac.SetPoolItems(ItemPoolType.POOL_TREASURE, { 101, 102, 103 })
        room:SetType(RoomType.ROOM_TREASURE)
        player._activeItems[ActiveSlot.SLOT_PRIMARY] = CollectibleType.COLLECTIBLE_D6

        local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 101, Vector(320, 260), { seed = 7771 })
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, player:GetDropRNG(), player)
        pedestal:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, 102, false, true, false)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, player:GetDropRNG(), player)

        local rData = SaveManager.GetRelicData(player, "isaac")
        assert(rData.imprintTotal == 1, "Expected Genesis Die imprintTotal == 1, got " .. tostring(rData.imprintTotal))
        local pedEntry = rData.pedestals[tostring(pedestal.InitSeed)]
        assert(type(pedEntry) == "table" and pedEntry.rerolls == 1, "Expected pedestal reroll record persisted")
        assert(pedestal.SubType == 103, "Expected quality-floor replacement to upgrade Q0 -> Q2 item 103, got " .. tostring(pedestal.SubType))
        return {
            imprintTotal = rData.imprintTotal,
            seedKey = tostring(pedestal.InitSeed),
            rerolls = pedEntry.rerolls,
            stats = {
                damage = rData.stats.damage,
                firedelay = rData.stats.firedelay,
                luck = rData.stats.luck,
                speed = rData.stats.speed,
            },
        }
    elseif case.key == "magdalene" then
        player._hearts = 6
        player._maxHearts = 6
        local baseDmg = player.Damage
        local heart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, Vector(320, 280), { price = 0 })
        local collideRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_HEART, heart, player)
        assert(collideRes == false, "Expected Chalice to intercept ground red heart at full HP")
        assert(not heart:Exists(), "Expected consumed red heart to be removed")
        local rData = SaveManager.GetRelicData(player, "magdalene")
        assert(rData.overflowStacks == 1, "Expected 1 Sacred Blood stack from full red heart, got " .. tostring(rData.overflowStacks))
        assert(player.Damage > baseDmg, "Expected Chalice damage bonus after CACHE_DAMAGE evaluation")
        return {
            overflowStacks = rData.overflowStacks,
            overflowHalfHearts = rData.overflowHalfHearts,
        }
    elseif case.key == "lost" then
        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, true, 1)
        room:SetType(RoomType.ROOM_DEFAULT)
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 100)
        local tear = T.SpawnTear(player.Position, Vector(10, 0), player)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        assert(tear:HasTearFlags(TearFlags.TEAR_SPECTRAL), "Expected Lantern tear to gain TEAR_SPECTRAL")
        assert(enemy.HitPoints < 100, "Expected Lantern opening spectral shockwave to damage enemy ahead")

        local baseDmg = player.Damage
        player:GetEffects():RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_HOLY_MANTLE, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(player.Damage == baseDmg * 2.0, "Expected Lantern Nether Fury to double damage after Mantle break")
        return {}
    elseif case.key == "t_isaac" then
        MockIsaac.RegisterCollectibleConfig(201, { Type = ItemType.ITEM_PASSIVE, Quality = 4, Name = "Test Q4 Evicted" })
        player:AddCollectible(201, 0, true)
        local baseDmg = player.Damage
        local baseDelay = player.MaxFireDelay
        local baseLuck = player.Luck
        player:RemoveCollectible(201)

        local rData = SaveManager.GetRelicData(player, "t_isaac")
        assert(rData.imprintedIds["201"] == true, "Expected Echoing Chest to record evicted item under string key '201'")
        assert(rData.echoCores == 1, "Expected Q4 eviction to grant 1 Echo Core")
        assert(player.Damage > baseDmg and player.MaxFireDelay < baseDelay and player.Luck > baseLuck,
            "Expected Echoing Chest stat bonuses to apply via cache evaluation")
        return {
            imprintCount = rData.imprintCount,
            echoCores = rData.echoCores,
            damage = rData.stats.damage,
        }
    elseif case.key == "t_cain" then
        MockIsaac.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_POLYPHEMUS, {
            Type = ItemType.ITEM_PASSIVE,
            Quality = 4,
            Name = "Polyphemus",
        })
        local bagId = CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING
        local baseDmg = player.Damage

        if Compat.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING") then
            for i = 1, 8 do
                local pickup = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_ETERNAL, player.Position, { seed = 8800 + i })
                T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, nil, player, pickup)
            end
        else
            T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, bagId, bagId, player:GetDropRNG(), player)
            T.FireCallback(ModCallbacks.MC_USE_ITEM, bagId, bagId, player:GetDropRNG(), player)
            for i = 1, 8 do
                local pickup = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_ETERNAL, player.Position, { seed = 8900 + i, price = 0 })
                T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, pickup)
            end
        end

        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, bagId, bagId, player:GetDropRNG(), player)
        player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)

        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS), "Expected Philosopher's Crucible to preserve crafted item")
        local rData = SaveManager.GetRelicData(player, "t_cain")
        assert(rData.overclockCount == 1, "Expected overclockCount == 1, got " .. tostring(rData.overclockCount))
        assert(rData.totalRareWeight == 16, "Expected 8 Eternal Hearts -> rareWeight 16, got " .. tostring(rData.totalRareWeight))
        assert(player.Damage > baseDmg, "Expected Philosopher's Crucible overclock damage bonus")
        return {
            overclockCount = rData.overclockCount,
            totalRareWeight = rData.totalRareWeight,
            damage = rData.stats.damage,
        }
    elseif case.key == "t_lost" then
        room:SetType(RoomType.ROOM_DEFAULT)
        room:SetClear(false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local baseDmg = player.Damage
        local baseDelay = player.MaxFireDelay
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)

        local rData = SaveManager.GetRelicData(player, "t_lost")
        assert(rData.sanctityStacks == 1, "Expected 1 Sanctity stack on hitless normal clear")
        assert(rData.noHitStreak == 1, "Expected noHitStreak == 1")
        assert(player.Damage > baseDmg and player.MaxFireDelay < baseDelay,
            "Expected Shattered Sanctity damage multiplier and TPS boost")
        return {
            sanctityStacks = rData.sanctityStacks,
            noHitStreak = rData.noHitStreak,
        }
    end

    error("Unhandled Phase 1 case: " .. tostring(case.key))
end

local function assertRestoredRelicData(case, player, snapshot)
    local SaveManager = ApexRelics.Ctx.SaveManager
    local rData = SaveManager.GetRelicData(player, case.key)

    if case.key == "isaac" then
        assert(rData.imprintTotal == snapshot.imprintTotal, "isaac imprintTotal did not restore")
        assert(type(rData.pedestals) == "table" and type(rData.pedestals[snapshot.seedKey]) == "table", "isaac pedestal table did not restore")
        assert(rData.pedestals[snapshot.seedKey].rerolls == snapshot.rerolls, "isaac reroll count did not restore")
        assert(math.abs((rData.stats.damage or 0) - (snapshot.stats.damage or 0)) < 1e-6, "isaac damage bonus did not restore")
    elseif case.key == "magdalene" then
        assert(rData.overflowStacks == snapshot.overflowStacks, "magdalene overflowStacks did not restore")
        assert(rData.overflowHalfHearts == snapshot.overflowHalfHearts, "magdalene overflowHalfHearts did not restore")
    elseif case.key == "t_isaac" then
        assert(rData.imprintCount == snapshot.imprintCount, "t_isaac imprintCount did not restore")
        assert(rData.echoCores == snapshot.echoCores, "t_isaac echoCores did not restore")
        assert(rData.imprintedIds["201"] == true, "t_isaac string-keyed imprintedIds did not restore")
    elseif case.key == "t_cain" then
        assert(rData.overclockCount == snapshot.overclockCount, "t_cain overclockCount did not restore")
        assert(rData.totalRareWeight == snapshot.totalRareWeight, "t_cain totalRareWeight did not restore")
        assert(math.abs((rData.stats.damage or 0) - (snapshot.damage or 0)) < 1e-6, "t_cain damage bonus did not restore")
    elseif case.key == "t_lost" then
        assert(rData.sanctityStacks == snapshot.sanctityStacks, "t_lost sanctityStacks did not restore")
        assert(rData.noHitStreak == snapshot.noHitStreak, "t_lost noHitStreak did not restore")
    end
end

local function runFullLifecycleForCase(case)
    -- 1) Boot real main.lua and start fresh run
    resetAndBoot(nil)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local Registry = ApexRelics.Ctx.Registry
    local SaveManager = ApexRelics.Ctx.SaveManager
    local playerType = PlayerType[case.playerTypeName]
    local rarePool = ItemPoolType[case.rarePoolName]
    local player = T.CreatePlayer(playerType, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
    local relicDef = Registry.GetByKey(case.key)
    local slotKey = SaveManager.GetPlayerSlotKey(player)
    assert(relicDef ~= nil and relicDef.itemId > 0, "Expected resolved relic for " .. case.key)

    -- 2) Natural rare-pool ascension
    local ascSeed = findAscendingSeed(rarePool, "standard", 100 + relicDef.index * 50)
    local selected = Game():GetItemPool():GetCollectible(rarePool, true, ascSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
    assert(not Registry.IsApexRelic(selected), "Pool draw must never return an Apex relic directly")
    local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, selected, Vector(320, 280), { seed = ascSeed })
    T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, pedestal)

    assert(pedestal.SubType == relicDef.itemId, case.key .. ": expected rare-pool pedestal to ascend to " .. relicDef.nameEN)
    assert(pedestal:GetData().ApexIsQ5 == true, case.key .. ": expected ApexIsQ5 pedestal tag")
    assert(SaveManager.HasRelicSpawned(slotKey) == true, case.key .. ": expected slot marked spawned")
    assert(SaveManager.HasRelicCollected(slotKey) == false, case.key .. ": expected slot not yet collected")

    -- 3) Collect pedestal -> Q5 Giantbook + SFX + HUD awakening
    player:AddCollectible(pedestal.SubType, 0, true)
    assert(SaveManager.HasRelicCollected(slotKey) == true, case.key .. ": expected slot marked collected")

    local awakenBookId = Isaac.GetGiantBookIdByName("ApexRelicAwaken")
    local awakenSfxId = Isaac.GetSoundIdByName("ApexRelicAwakenSfx")
    local overlays = T.GetOverlaysShown()
    assert(#overlays == 1 and overlays[1].id == awakenBookId, case.key .. ": expected ApexRelicAwaken Giantbook once")
    assert(countSfx(awakenSfxId) == 1, case.key .. ": expected ApexRelicAwakenSfx once")
    local hudTexts = T.GetHudTexts()
    assert(#hudTexts == 1 and hudTexts[1].title == relicDef.nameEN and hudTexts[1].subtitle == relicDef.subtitleEN,
        case.key .. ": expected HUD banner with relic title and subtitle")

    -- 4) Core relic effect executes cleanly
    local snapshot = exerciseCoreEffect(case, player)

    -- 5) Exit & Continue save restoration
    T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
    local savedJson = Isaac.LoadModData(ApexRelics.Mod)
    assert(type(savedJson) == "string" and #savedJson > 0, case.key .. ": expected non-empty serialized save payload")

    resetAndBoot(savedJson)
    SaveManager = ApexRelics.Ctx.SaveManager
    Registry = ApexRelics.Ctx.Registry
    local restoredPlayer = T.CreatePlayer(playerType, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
    local restoredSlot = SaveManager.GetPlayerSlotKey(restoredPlayer)
    assert(SaveManager.HasRelicSpawned(restoredSlot) == true, case.key .. ": expected spawned flag restored")
    assert(SaveManager.HasRelicCollected(restoredSlot) == true, case.key .. ": expected collected flag restored")
    assertRestoredRelicData(case, restoredPlayer, snapshot)

    -- 6) Mom Pity Altar skipped when relic is already collected
    setupMomBossRoom(case.momBossId)
    T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)
    assert(#findSpawnedAltars() == 0, case.key .. ": expected Mom Pity Altar skipped when relic already collected")

    -- 7) Fresh run: Mom Pity Altar spawns and purchases safely (non-lethal) when uncollected
    resetAndBoot(nil)
    SaveManager = ApexRelics.Ctx.SaveManager
    Registry = ApexRelics.Ctx.Registry
    relicDef = Registry.GetByKey(case.key)
    local uncollected = T.CreatePlayer(playerType, {
        controllerIndex = 0,
        hearts = 1,
        maxHearts = 2,
        soulHearts = 0,
        coins = 0,
    })
    setupMomBossRoom(case.momBossId)
    T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)

    local altars = findSpawnedAltars()
    assert(#altars == 1, case.key .. ": expected 1 Mom Pity Altar spawned when uncollected (bossId=" .. tostring(case.momBossId) .. ")")
    local altar = altars[1]
    assert(altar.SubType == relicDef.itemId, case.key .. ": expected altar to offer player's own relic")

    local payRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_COLLECTIBLE, altar, uncollected)
    assert(payRes == false, case.key .. ": expected altar collision intercepted")
    assert(not altar:Exists(), case.key .. ": expected altar pedestal consumed on purchase")
    assert(uncollected:GetHearts() >= 1, case.key .. ": expected non-lethal altar purchase (HP >= 1 half-heart)")
    assert(uncollected:HasCollectible(relicDef.itemId), case.key .. ": expected player to receive relic from altar")
    assert(SaveManager.HasRelicCollected(SaveManager.GetPlayerSlotKey(uncollected)) == true,
        case.key .. ": expected altar purchase to mark slot collected")
    assert(countSfx(Isaac.GetSoundIdByName("ApexAltarPaySfx")) == 1, case.key .. ": expected ApexAltarPaySfx once")
    assert(countSfx(Isaac.GetSoundIdByName("ApexRelicAwakenSfx")) == 1, case.key .. ": expected ApexRelicAwakenSfx once on altar purchase")
    assert(#T.GetOverlaysShown() == 1, case.key .. ": expected Giantbook overlay once on altar purchase")
end

local function testZeroForeignLeakageAndSpindown()
    local allPools = {
        ItemPoolType.POOL_TREASURE,
        ItemPoolType.POOL_SHOP,
        ItemPoolType.POOL_BOSS,
        ItemPoolType.POOL_DEVIL,
        ItemPoolType.POOL_ANGEL,
        ItemPoolType.POOL_SECRET,
        ItemPoolType.POOL_LIBRARY,
        ItemPoolType.POOL_CURSE,
        ItemPoolType.POOL_PLANETARIUM,
        ItemPoolType.POOL_ULTRA_SECRET,
    }

    for _, case in ipairs(PHASE1_CASES) do
        resetAndBoot(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local Registry = ApexRelics.Ctx.Registry
        local allDefs = Registry.GetAll()
        assert(#allDefs == 34, "Expected 34 registered Apex relics")

        local player = T.CreatePlayer(PlayerType[case.playerTypeName], { controllerIndex = 0 })
        local ownDef = Registry.GetByKey(case.key)
        local itemPool = Game():GetItemPool()
        local ownAscensions = 0

        -- 200 simulated pool draws (mixing normal items and forced foreign relic hits)
        for draw = 1, 200 do
            local poolType = allPools[((draw - 1) % #allPools) + 1]
            local seed = 5000 + ownDef.index * 1000 + draw
            local candidate = CollectibleType.COLLECTIBLE_SAD_ONION
            if draw <= 34 then
                candidate = allDefs[draw].itemId
            end
            local resolved = itemPool:GetCollectible(poolType, true, seed, candidate)
            assert(not Registry.IsApexRelic(resolved),
                case.key .. " draw " .. tostring(draw) .. ": MC_POST_GET_COLLECTIBLE leaked Apex relic id=" .. tostring(resolved))

            local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, resolved, Vector(200, 200), { seed = seed })
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, pedestal)
            if Registry.IsApexRelic(pedestal.SubType) then
                assert(pedestal.SubType == ownDef.itemId,
                    case.key .. " draw " .. tostring(draw) .. ": foreign relic leaked (got id=" .. tostring(pedestal.SubType) .. ")")
                ownAscensions = ownAscensions + 1
                assert(ownAscensions <= 1, case.key .. ": own relic ascended more than once across 200 draws")
            end
            pedestal:Remove()
        end

        -- Spindown Dice morph steps: non-relic pedestal morphing into any of the 34 relic IDs redirects cleanly.
        local minRelicId = allDefs[1].itemId
        local maxRelicId = allDefs[1].itemId
        for _, def in ipairs(allDefs) do
            if def.itemId < minRelicId then minRelicId = def.itemId end
            if def.itemId > maxRelicId then maxRelicId = def.itemId end
        end

        local probe = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(260, 200), { seed = 99999 })
        for _, def in ipairs(allDefs) do
            probe.SubType = CollectibleType.COLLECTIBLE_SAD_ONION
            local okMorph = probe:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, def.itemId, false, true, false)
            assert(okMorph == true, "Expected Spindown morph from non-relic pedestal to redirect rather than fail")
            assert(not Registry.IsApexRelic(probe.SubType),
                case.key .. ": Spindown morph landed on Apex relic " .. def.key .. " (id=" .. tostring(probe.SubType) .. ")")
        end

        -- Stepping down from just above the contiguous Apex ID block skips straight past all 34 relics.
        probe.SubType = maxRelicId + 1
        local okStep = probe:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, maxRelicId, false, true, false)
        assert(okStep == true and probe.SubType == minRelicId - 1,
            case.key .. ": Expected Spindown step from maxRelicId+1 to skip to minRelicId-1, got " .. tostring(probe.SubType))

        -- Existing Apex pedestals refuse morphs into other collectibles.
        for _, def in ipairs(allDefs) do
            probe.SubType = def.itemId
            local blocked = probe:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, false, true, false)
            assert(blocked == false and probe.SubType == def.itemId,
                case.key .. ": Expected existing Apex pedestal " .. def.key .. " to block morph")
        end
    end
end

local spec = {}
for _, case in ipairs(PHASE1_CASES) do
    spec["test_e2e_vertical_slice_" .. case.key] = function()
        runFullLifecycleForCase(case)
    end
end
spec.test_e2e_zero_foreign_relic_leakage_200_draws_and_spindown = testZeroForeignLeakageAndSpindown

return spec
