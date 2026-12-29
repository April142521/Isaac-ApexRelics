local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.31_t_apollyon"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local Plague = require("scripts.items.tainted.31_t_apollyon")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTApollyon", 1)
    SaveManager.Init(mod)
    Plague.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, Plague
end

local function simulateAbyssConsume(player, itemId)
    local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_ABYSS)
    local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, itemId, Vector(340, 280))
    T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng, player, 0, ActiveSlot.SLOT_POCKET, 0)
    T.TriggerPickupVoidedAbyss(pedestal)
    -- Vanilla Abyss spawns 1 locust per consumed pedestal
    local vanillaLocust = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, itemId, pedestal.Position, player)
    T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng, player, 0, ActiveSlot.SLOT_POCKET, 0)
    return vanillaLocust
end

return {
    test_non_holder_ignored_and_no_save_bloat = function()
        local _, _, _, SaveManager, _, Plague = setup()
        T.RegisterCollectibleConfig(404, { Name = "TestQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })

        local p = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B)
        local vanilla = simulateAbyssConsume(p, 404)
        local locusts = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        assert(#locusts == 1, "Non-holder must not spawn extra Abyss locusts")
        assert(Plague.GetLocustMutation(vanilla) == nil, "Non-holder locust must not mutate")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_apollyon == nil)
    end,

    test_abyss_quality_scales_1_to_3_mutated_locusts_and_persists_mutations = function()
        local _, _, Registry, SaveManager, _, Plague = setup()
        T.RegisterCollectibleConfig(401, { Name = "AbyssQ1", Quality = 1, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(403, { Name = "AbyssQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(404, { Name = "AbyssQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })

        local def = Registry.GetByKey("t_apollyon")
        local p = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B)
        p:AddCollectible(def.itemId, 0, true)

        -- Q1 -> total 1 locust (0 extra + 1 vanilla)
        simulateAbyssConsume(p, 401)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 1, "Q1 item should yield 1 total locust")

        -- Q3 -> +2 total locusts (1 extra + 1 vanilla -> 3 cumulative)
        simulateAbyssConsume(p, 403)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 3, "Q3 item should yield 2 total locusts")

        -- Q4 -> +3 total locusts (2 extra + 1 vanilla -> 6 cumulative)
        simulateAbyssConsume(p, 404)
        local allLocusts = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        assert(#allLocusts == 6, "Q4 item should yield 3 total locusts (6 cumulative), got " .. tostring(#allLocusts))

        local validMut = { bomb = true, arc = true, frost = true, split = true, laser = true }
        local rData = SaveManager.GetRelicData(p, "t_apollyon")
        for _, loc in ipairs(allLocusts) do
            local m = Plague.GetLocustMutation(loc)
            assert(m ~= nil and validMut[m] == true, "Every Abyss locust must have a valid Calamity Mutation, got " .. tostring(m))
            assert(rData.mutations[tostring(loc.InitSeed)] == m, "Mutation must persist in SaveManager by tostring(InitSeed)")
        end
    end,

    test_all_five_calamity_mutations_trigger_safely = function()
        local _, _, Registry, _, _, Plague = setup()
        local def = Registry.GetByKey("t_apollyon")
        local p = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B, { damage = 5.0, hearts = 6, maxHearts = 6 })
        p:AddCollectible(def.itemId, 0, true)

        -- 1. Bomb mutation: AoE + bullet clear, zero self-damage to player
        local locBomb = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(300, 260), p)
        Plague.AssignLocustMutation(p, locBomb, "bomb")
        local f1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 260), 100)
        local fNear = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 260), 100)
        local proj = T.SpawnProjectile(Vector(330, 260), Vector(-2, 0), f1)
        f1:TakeDamage(5, 0, EntityRef(locBomb), 0)
        assert(fNear.HitPoints < 100, "Bomb mutation must damage nearby enemy")
        assert(not proj:Exists(), "Bomb mutation must clear enemy projectiles")
        assert(p:GetHearts() == 6, "Bomb mutation must NEVER self-damage player")

        -- 2. Arc mutation: electric beam with DisableFollowParent + RecalculateSamplesNextUpdate + CollisionDamage=0 + chain dmg
        T.AdvanceFrames(30)
        local locArc = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(200, 260), p)
        Plague.AssignLocustMutation(p, locArc, "arc")
        local a1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 260), 100)
        local a2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 260), 100)
        a1:TakeDamage(5, 0, EntityRef(locArc), 0)
        assert(a2.HitPoints < 100, "Arc mutation must chain-damage nearby foe")
        local elec = Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.ELECTRIC)
        assert(#elec >= 1 and elec[1].DisableFollowParent == true and elec[1]._recalcSamplesCalled == true and elec[1].CollisionDamage == 0,
            "Arc laser must set DisableFollowParent, RecalculateSamplesNextUpdate, and CollisionDamage=0")

        -- 3. Frost mutation: freeze + slow + FLAG_ICE + bonus dmg
        T.AdvanceFrames(30)
        local locFrost = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(150, 260), p)
        Plague.AssignLocustMutation(p, locFrost, "frost")
        local fr = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(150, 260), 100)
        fr:TakeDamage(5, 0, EntityRef(locFrost), 0)
        assert(fr:HasEntityFlags(EntityFlag.FLAG_FREEZE) and fr:HasEntityFlags(EntityFlag.FLAG_SLOW) and fr:HasEntityFlags(EntityFlag.FLAG_ICE),
            "Frost mutation must apply freeze, slow, and FLAG_ICE")
        assert(fr.HitPoints < 95, "Frost mutation must apply bonus shatter damage")

        -- 4. Split mutation: 3 airborne homing tears
        T.AdvanceFrames(30)
        local locSplit = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(400, 260), p)
        Plague.AssignLocustMutation(p, locSplit, "split")
        local sp = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 100)
        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        sp:TakeDamage(5, 0, EntityRef(locSplit), 0)
        local tearsNow = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#tearsNow - tearsBefore == 3, "Split mutation must spawn 3 homing tears")
        for i = tearsBefore + 1, #tearsNow do
            assert(tearsNow[i].Height == -23.75 and tearsNow[i]:HasTearFlags(TearFlags.TEAR_HOMING))
        end

        -- 5. Laser mutation: homing visual laser + controlled bonus dmg
        T.AdvanceFrames(30)
        local locLaser = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(450, 260), p)
        Plague.AssignLocustMutation(p, locLaser, "laser")
        local lz = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 260), 100)
        lz:TakeDamage(5, 0, EntityRef(locLaser), 0)
        assert(lz.HitPoints < 95, "Laser mutation must deal controlled bonus damage")
        local beams = Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.THIN_RED)
        assert(#beams >= 1 and beams[#beams].DisableFollowParent == true and beams[#beams]._recalcSamplesCalled == true and beams[#beams].CollisionDamage == 0)
    end,

    test_six_locust_kills_hatch_floor_worker_reconcile_continue_and_purge_new_level = function()
        local _, _, Registry, SaveManager = setup()
        local def = Registry.GetByKey("t_apollyon")
        local p = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B, { damage = 20.0 })
        p:AddCollectible(def.itemId, 0, true)

        local hunter = T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(300, 260), p)
        for i = 1, 6 do
            local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300 + i, 260), 10)
            foe:TakeDamage(20, 0, EntityRef(hunter), 0)
        end

        local rData = SaveManager.GetRelicData(p, "t_apollyon")
        assert(rData.floorWorkerCount == 1, "6 locust kills must hatch 1 floor worker locust, got " .. tostring(rData.floorWorkerCount))
        local locusts = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        assert(#locusts == 2, "Expected original locust + 1 hatched worker locust, got " .. tostring(#locusts))

        -- Save & Continue reconciles missing worker locusts cleanly without duplicating
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.ClearRoomEntities()
        T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 0, Vector(300, 260), p) -- original permanent locust
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 2,
            "Continue must restore persisted floor worker without duplicating")

        -- New level purges temporary floor worker locusts and resets count
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        assert(SaveManager.GetRelicData(p, "t_apollyon").floorWorkerCount == 0, "New level must reset floorWorkerCount to 0")
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 1,
            "New level must remove temporary floor worker locusts while keeping permanent locusts")
    end,

    test_coop_non_holder_abyss_no_hijack_continue_seed_rebind_and_add_locust = function()
        local _, _, Registry, SaveManager, _, Plague = setup()
        T.RegisterCollectibleConfig(414, { Name = "CoopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })

        local p1NonHolder = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B, { controllerIndex = 0 })
        local p2Holder = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B, { controllerIndex = 1 })
        p2Holder:AddCollectible(Registry.GetByKey("t_apollyon").itemId, 0, true)

        -- P1 (non-holder) casts Abyss -> must NOT hijack P2's Plague to spawn extra mutated locusts!
        local ped = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 414, Vector(340, 280))
        local rng1 = p1NonHolder:GetCollectibleRNG(CollectibleType.COLLECTIBLE_ABYSS)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng1, p1NonHolder, 0, ActiveSlot.SLOT_POCKET, 0)
        T.TriggerPickupVoidedAbyss(ped)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng1, p1NonHolder, 0, ActiveSlot.SLOT_POCKET, 0)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 0,
            "Co-op non-holder P1 casting Abyss must NEVER hijack P2's Plague of the Abyss")

        -- P2 casts Abyss -> extra locusts created via real player:AddLocust (which returns void/nil!) and never double-spawned
        local ped2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 414, Vector(360, 280))
        local rng2 = p2Holder:GetCollectibleRNG(CollectibleType.COLLECTIBLE_ABYSS)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng2, p2Holder, 0, ActiveSlot.SLOT_POCKET, 0)
        T.TriggerPickupVoidedAbyss(ped2)
        local addRet = p2Holder:AddLocust(414, ped2.Position)
        assert(addRet == nil, "Mock EntityPlayer:AddLocust must return nil (void) like real REPENTOGON")
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, rng2, p2Holder, 0, ActiveSlot.SLOT_POCKET, 0)
        local p2Locusts = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        assert(#p2Locusts == 3, "Expected strictly 3 total locusts for Q4 Abyss (no fallback double-spawn), got " .. tostring(#p2Locusts))
        for _, loc in ipairs(p2Locusts) do
            assert(loc._addedViaAddLocust == true, "Extra Abyss locusts must use real player:AddLocust()")
            assert(Plague.GetLocustMutation(loc) ~= nil, "Every AddLocust locust must receive its Calamity Mutation")
        end

        -- Hatch 1 worker via 6 kills -> must spawn strictly 1 worker (not 2) and record its InitSeed in workerSeeds
        local rData = SaveManager.GetRelicData(p2Holder, "t_apollyon")
        local hunter = p2Locusts[1]
        for i = 1, 6 do
            local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300 + i * 2, 260), 5)
            foe:TakeDamage(20, 0, EntityRef(hunter), 0)
        end
        local afterHatch = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        assert(#afterHatch == 4, "6 kills with void AddLocust must spawn strictly 1 worker (4 total), got " .. tostring(#afterHatch))
        local workerSeedCount = 0
        for _ in pairs(rData.workerSeeds) do
            workerSeedCount = workerSeedCount + 1
        end
        assert(workerSeedCount == 1, "Hatched worker InitSeed must be recorded in rData.workerSeeds, got " .. tostring(workerSeedCount))

        -- Simulate Save & Continue where engine regenerates fresh InitSeeds AND fires MC_POST_NEW_LEVEL before MC_POST_GAME_STARTED(true)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.ClearRoomEntities()
        -- Engine reconstructs 3 permanent locusts (SubType=414) + 1 worker (SubType=0) for P2, plus 1 worker for P1 (co-op)
        p1NonHolder:AddCollectible(Registry.GetByKey("t_apollyon").itemId, 0, true)
        p1NonHolder:AddLocust(0, Vector(240, 260))
        local p1All = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        local p1Worker = p1All[#p1All]
        p1Worker:GetData().ApexWorkerLocust = true

        p2Holder:AddLocust(414, Vector(300, 260))
        p2Holder:AddLocust(414, Vector(310, 260))
        p2Holder:AddLocust(414, Vector(320, 260))
        p2Holder:AddLocust(0, Vector(330, 260)) -- brand new InitSeed, empty GetData!
        local allAfterRebuild = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)
        local reconstructedWorker = allAfterRebuild[#allAfterRebuild]
        -- Real Continue order: MC_POST_NEW_ROOM -> MC_POST_NEW_LEVEL -> MC_POST_GAME_STARTED(true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p2Holder)

        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 5,
            "Continue with regenerated InitSeeds must adopt existing SubType=0 worker (4 P2 + 1 P1 = 5 total, zero duplicates), got " .. tostring(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST)))
        local p2DataAfter = SaveManager.GetRelicData(p2Holder, "t_apollyon")
        assert(p2DataAfter.workerSeeds[tostring(p1Worker.InitSeed)] == nil,
            "P2's workerSeeds must NEVER capture P1's co-op worker InitSeed")
        -- And real next-floor transition purges adopted workers cleanly!
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 3,
            "Real MC_POST_NEW_LEVEL must purge reconstructed worker locusts cleanly")
        assert(not reconstructedWorker:Exists(), "Adopted worker locust must be removed on new level")
    end,
}
