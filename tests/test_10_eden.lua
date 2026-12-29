local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function registerTestPassives()
    -- High-quality (Q3-Q4) passives
    T.RegisterCollectibleConfig(101, { Name = "Test Q3 Alpha", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(102, { Name = "Test Q4 Beta", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    T.RegisterCollectibleConfig(103, { Name = "Test Q3 Gamma", Type = ItemType.ITEM_FAMILIAR, Quality = 3 })
    T.RegisterCollectibleConfig(104, { Name = "Test Q4 Delta", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    -- Lower-quality (Q0-Q2) passives
    T.RegisterCollectibleConfig(201, { Name = "Test Q1 Epsilon", Type = ItemType.ITEM_PASSIVE, Quality = 1 })
    T.RegisterCollectibleConfig(202, { Name = "Test Q2 Zeta", Type = ItemType.ITEM_PASSIVE, Quality = 2 })
    T.RegisterCollectibleConfig(203, { Name = "Test Q0 Eta", Type = ItemType.ITEM_PASSIVE, Quality = 0 })
    -- Active, quest, hidden, locked, and TAG_NO_EDEN items (must ALL be excluded from compilation)
    T.RegisterCollectibleConfig(301, { Name = "Test Active", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(302, { Name = "Test Quest", Type = ItemType.ITEM_PASSIVE, Quality = 4, Tags = ItemConfig.TAG_QUEST })
    T.RegisterCollectibleConfig(656, { Name = "Damocles Passive", Type = ItemType.ITEM_PASSIVE, Quality = 4, Hidden = true })
    T.RegisterCollectibleConfig(303, { Name = "Locked Q4", Type = ItemType.ITEM_PASSIVE, Quality = 4, Available = false })
    T.RegisterCollectibleConfig(304, { Name = "No Eden Q4", Type = ItemType.ITEM_PASSIVE, Quality = 4, Tags = ItemConfig.TAG_NO_EDEN })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_BREAKFAST, { Name = "Breakfast", Type = ItemType.ITEM_PASSIVE, Quality = 1 })
end

local function setupEden(savedJson)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    registerTestPassives()
    local mod = RegisterMod("EdenRelicTest", 1)
    if savedJson ~= nil then
        mod:SaveData(savedJson)
    end
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local PrimeSeed = loadFresh("scripts.items.normal.10_eden")
    PrimeSeed.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, PrimeSeed
end

local function findChoicePedestals()
    local out = {}
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)) do
        local d = ent:GetData()
        if d and type(d.ApexEdenChoice) == "table" then
            out[#out + 1] = ent
        end
    end
    return out
end

return {
    test_floor_compilation_grants_two_distinct_passives_with_q3_plus_and_rotates_on_new_level = function()
        local _, Compat, Registry, SaveManager, _, PrimeSeed = setupEden(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        Game():GetLevel():SetStage(LevelStage.STAGE1_1, StageType.STAGETYPE_ORIGINAL)

        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN, { controllerIndex = 0 })
        local def = Registry.GetByKey("eden")
        eden:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)

        local rData = SaveManager.GetRelicData(eden, "eden")
        assert(type(rData.compiledA) == "number" and rData.compiledA > 0, "Expected compiledA > 0")
        assert(type(rData.compiledB) == "number" and rData.compiledB > 0, "Expected compiledB > 0")
        assert(rData.compiledA ~= rData.compiledB, "Expected 2 distinct compiled passives")
        assert(Compat.GetItemQuality(rData.compiledA) >= 3, "Expected compiledA Quality >= 3")
        assert(not Registry.IsApexRelic(rData.compiledA) and not Registry.IsApexRelic(rData.compiledB))
        assert(rData.compiledA ~= 301 and rData.compiledB ~= 301, "Must not compile active items")
        assert(rData.compiledA ~= 302 and rData.compiledB ~= 302, "Must not compile quest items")
        assert(Compat.GetInnateCollectibleCount(eden, rData.compiledA, "apex_eden") == 1, "Expected 1 innate copy of compiledA")
        assert(Compat.GetInnateCollectibleCount(eden, rData.compiledB, "apex_eden") == 1, "Expected 1 innate copy of compiledB")

        -- Hidden (Damocles Passive), locked, and TAG_NO_EDEN items must never be rolled across 30 seeds
        for s = 1, 30 do
            local a, b = PrimeSeed.RollFloorCompiledPair(eden, 700 + s)
            assert(a ~= 656 and b ~= 656, "Must NEVER compile hidden COLLECTIBLE_DAMOCLES_PASSIVE (656)")
            assert(a ~= 303 and b ~= 303, "Must NEVER compile locked item (IsAvailable == false)")
            assert(a ~= 304 and b ~= 304, "Must NEVER compile TAG_NO_EDEN item")
        end

        -- Room re-entry on the same floor must NOT re-roll compiled items
        local firstA, firstB = rData.compiledA, rData.compiledB
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)
        assert(rData.compiledA == firstA and rData.compiledB == firstB, "Same floor must not re-roll compiled pair")

        -- Advancing to next floor revokes old temporary innate copies and compiles a new pair
        Game():GetLevel():SetStage(LevelStage.STAGE1_2, StageType.STAGETYPE_ORIGINAL)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)

        if rData.compiledA ~= firstA and rData.compiledB ~= firstA then
            assert(Compat.GetInnateCollectibleCount(eden, firstA, "apex_eden") == 0, "Old floor compiledA must be revoked")
        end
        if rData.compiledA ~= firstB and rData.compiledB ~= firstB then
            assert(Compat.GetInnateCollectibleCount(eden, firstB, "apex_eden") == 0, "Old floor compiledB must be revoked")
        end
        assert(Compat.GetInnateCollectibleCount(eden, rData.compiledA, "apex_eden") == 1)
        assert(Compat.GetInnateCollectibleCount(eden, rData.compiledB, "apex_eden") == 1)
        assert(PrimeSeed.Key == "eden")

        -- Forget Me Now / 5-pip Dice Room (MC_POST_NEW_LEVEL on identical stage:stageType) must recompile & reset Boss choice
        rData.bossChoiceResolved = true
        local prevFloorKey = rData.compiledFloorKey
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)
        assert(rData.compiledFloorKey ~= prevFloorKey, "Same-stage Forget Me Now / 5-pip Dice must advance floorGen")
        assert(rData.bossChoiceResolved == false, "Same-stage replay must re-enable Boss 3-choice")

        -- Glowing Hourglass rollback to before picking up Prime Seed revokes innate items immediately
        local curA, curB = rData.compiledA, rData.compiledB
        eden:RemoveCollectible(def.itemId)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)
        assert(Compat.GetInnateCollectibleCount(eden, curA, "apex_eden") == 0, "Hourglass/loss of Prime Seed must revoke innate compiledA")
        assert(Compat.GetInnateCollectibleCount(eden, curB, "apex_eden") == 0, "Hourglass/loss of Prime Seed must revoke innate compiledB")
    end,

    test_save_continue_reapplies_innate_items_once_without_stacking = function()
        local mod, Compat, Registry, SaveManager = setupEden(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        Game():GetLevel():SetStage(LevelStage.STAGE2_1, StageType.STAGETYPE_ORIGINAL)

        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN, { controllerIndex = 0 })
        local def = Registry.GetByKey("eden")
        eden:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)

        local rData = SaveManager.GetRelicData(eden, "eden")
        local compA, compB = rData.compiledA, rData.compiledB
        assert(Compat.GetInnateCollectibleCount(eden, compA, "apex_eden") == 1 and Compat.GetInnateCollectibleCount(eden, compB, "apex_eden") == 1)

        -- Save & Continue (real order: MC_POST_NEW_ROOM -> MC_POST_GAME_STARTED(true) -> MC_POST_PEFFECT_UPDATE)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = Isaac.LoadModData(mod)

        local _, Compat2, Reg2, Save2 = setupEden(savedJson)
        Game():GetLevel():SetStage(LevelStage.STAGE2_1, StageType.STAGETYPE_ORIGINAL)
        local restored = T.CreatePlayer(PlayerType.PLAYER_EDEN, { controllerIndex = 0 })
        restored:AddCollectible(Reg2.GetByKey("eden").itemId, 0, false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(Compat2.GetInnateCollectibleCount(restored, compA, "apex_eden") == 0, "Mock continue must clear innate copies before reconcile")

        -- Multiple peffect ticks must re-apply exactly once (count == 1, never 2+)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        assert(Compat2.GetInnateCollectibleCount(restored, compA, "apex_eden") == 1, "Expected exactly 1 restored innate copy of compA")
        assert(Compat2.GetInnateCollectibleCount(restored, compB, "apex_eden") == 1, "Expected exactly 1 restored innate copy of compB")
        local restoredData = Save2.GetRelicData(restored, "eden")
        assert(restoredData.compiledA == compA and restoredData.compiledB == compB)

        -- Warm Exit-to-Menu -> Continue (same Lua VM, NO module reload/Init):
        -- Pre-start MC_POST_NEW_ROOM / MC_POST_NEW_LEVEL must NOT roll or orphan extra innate passives!
        local prevGen = restoredData.floorGen
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        assert(Save2.GetRelicData(restored, "eden").floorGen == prevGen,
            "Warm Continue pre-start MC_POST_NEW_LEVEL must NOT run before MC_POST_GAME_STARTED(true)")
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        local afterWarm = Save2.GetRelicData(restored, "eden")
        assert(afterWarm.floorGen == prevGen, "Warm Continue must NOT increment floorGen during pre-start MC_POST_NEW_LEVEL")
        assert(afterWarm.compiledA == compA and afterWarm.compiledB == compB, "Warm Continue must preserve compiled pair")
        local totalInnate = 0
        for _, id in ipairs({ 101, 102, 103, 104, 201, 202, 203 }) do
            totalInnate = totalInnate + Compat2.GetInnateCollectibleCount(restored, id, "apex_eden")
        end
        assert(totalInnate == 2, "Warm Continue must NOT leak orphaned innate items (expected 2 total, got " .. tostring(totalInnate) .. ")")
    end,

    test_boss_three_choice_keep_a_converts_innate_to_permanent_and_blocks_coop_thief = function()
        local mod, Compat, Registry, SaveManager = setupEden(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        Game():GetLevel():SetStage(LevelStage.STAGE2_2, StageType.STAGETYPE_ORIGINAL)

        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN, { controllerIndex = 0 })
        local thief = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        local def = Registry.GetByKey("eden")
        eden:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)

        local rData = SaveManager.GetRelicData(eden, "eden")
        local compA, compB = rData.compiledA, rData.compiledB

        -- Clear Boss room -> spawns 3 mutually exclusive choice pedestals persisted by InitSeed
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_BOSS)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)

        local pedestals = findChoicePedestals()
        assert(#pedestals == 3, "Expected 3 Boss choice pedestals, got " .. tostring(#pedestals))
        local byChoice = {}
        local optIdx = pedestals[1].OptionsPickupIndex
        assert(optIdx > 0, "Expected non-zero OptionsPickupIndex")
        for _, p in ipairs(pedestals) do
            assert(p.OptionsPickupIndex == optIdx, "All 3 pedestals must share one OptionsPickupIndex")
            local entry = SaveManager.GetRunState().edenChoices[tostring(p.InitSeed)]
            assert(type(entry) == "table", "Each choice pedestal must persist in SaveManager by tostring(InitSeed)")
            byChoice[entry.choice] = p
        end
        assert(byChoice.keep_a ~= nil and byChoice.keep_a.SubType == compA)
        assert(byChoice.keep_b ~= nil and byChoice.keep_b.SubType == compB)
        assert(byChoice.reforge ~= nil and byChoice.reforge.SubType == def.itemId)

        -- Simulate GetData wipe (room re-entry / Save & Continue) and verify rehydration from SaveManager
        for _, p in ipairs(pedestals) do
            p._data = {}
        end

        -- D6 / reroll morph MUST be blocked even when MC_PRE_PICKUP_MORPH fires with nil filter param (real REPENTOGON)
        local morphRes = byChoice.keep_a:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BREAKFAST, false, true, false)
        assert(morphRes == false and byChoice.keep_a.SubType == compA,
            "Eden Boss choice pedestal must block MC_PRE_PICKUP_MORPH rerolls")

        -- Non-owner co-op player is blocked and leaves all 3 pedestals intact
        local thiefRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_COLLECTIBLE, byChoice.keep_a, thief)
        assert(thiefRes == false, "Non-owner co-op player must be blocked")
        assert(byChoice.keep_a:Exists() and byChoice.keep_b:Exists() and byChoice.reforge:Exists())

        -- Owner picks keep_a -> innate copy revoked, real permanent copy granted (total count == 1), siblings vanished
        local ownerRes = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_COLLECTIBLE, byChoice.keep_a, eden)
        assert(ownerRes == false, "Owner touch must handle atomically and return false")
        assert(not byChoice.keep_a:Exists() and not byChoice.keep_b:Exists() and not byChoice.reforge:Exists(),
            "All 3 choice pedestals must vanish immediately upon selection")
        assert(Compat.GetInnateCollectibleCount(eden, compA, "apex_eden") == 0, "Chosen compiledA innate copy must be revoked")
        assert(eden:GetCollectibleNum(compA, true, true) == 1, "Chosen compiledA must be granted permanently")
        assert(eden:GetCollectibleNum(compA) == 1, "Total count of chosen item must be exactly 1 (no innate+real double)")
        assert(Compat.GetInnateCollectibleCount(eden, compB, "apex_eden") == 1, "Unchosen compiledB stays active until floor end")
        assert(rData.bossChoiceResolved == true)

        -- Floor transition keeps permanent compA while revoking temporary compB
        Game():GetLevel():SetStage(LevelStage.STAGE3_1, StageType.STAGETYPE_ORIGINAL)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)
        assert(eden:GetCollectibleNum(compA, true, true) == 1, "Permanent compA must persist onto next floor")
        if rData.compiledA ~= compB and rData.compiledB ~= compB then
            assert(Compat.GetInnateCollectibleCount(eden, compB, "apex_eden") == 0, "Temporary compB must be revoked on next floor")
        end

        -- Save & Continue preserves resolved state with clean JSON
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        assert(#Isaac.LoadModData(mod) > 0)
    end,

    test_boss_choice_reforge_applies_non_decreasing_stats_without_duplicating_prime_seed = function()
        local _, _, Registry, SaveManager, _, PrimeSeed = setupEden(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        Game():GetLevel():SetStage(LevelStage.STAGE1_1, StageType.STAGETYPE_ORIGINAL)

        -- Pure helper check across 20 seeds
        for s = 1, 20 do
            local delta = PrimeSeed.ComputeNonDecreasingReforge({ damage = 3.5, tps = 2.73, speed = 1.0, range = 6.5, luck = 0 }, 900 + s)
            assert(delta.damage >= 0.5 and delta.tps >= 0.35 and delta.speed >= 0.08 and delta.range >= 0.8 and delta.luck >= 1.0,
                "Reforge must be strictly non-decreasing on every stat")
        end

        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN, {
            controllerIndex = 0,
            damage = 3.5,
            maxFireDelay = 10.0,
            moveSpeed = 1.0,
            tearRange = 260.0,
            luck = 0.0,
        })
        local def = Registry.GetByKey("eden")
        eden:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, eden)

        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_BOSS)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)

        local reforgePed = nil
        for _, p in ipairs(findChoicePedestals()) do
            if p:GetData().ApexEdenChoice.choice == "reforge" then
                reforgePed = p
            end
        end
        assert(reforgePed ~= nil, "Expected Reforge+ pedestal")

        local res = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_COLLECTIBLE, reforgePed, eden)
        assert(res == false)
        assert(eden:GetCollectibleNum(def.itemId, true, true) == 1, "Reforge+ must NEVER grant duplicate Prime Seed")
        assert(eden.Damage >= 4.0, "Expected non-decreasing damage boost, got " .. tostring(eden.Damage))
        assert(eden.MaxFireDelay < 10.0, "Expected non-decreasing tears boost")
        assert(eden.MoveSpeed >= 1.08, "Expected non-decreasing speed boost")
        assert(eden.TearRange >= 292.0, "Expected non-decreasing range boost")
        assert(eden.Luck >= 1.0, "Expected non-decreasing luck boost")

        -- Non-holder in Greed mode or normal Boss room spawns 0 choice pedestals
        T.SetGreedMode(true)
        local other = T.CreatePlayer(PlayerType.PLAYER_EDEN, { controllerIndex = 1 })
        other:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, other)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)
        assert(#findChoicePedestals() == 0, "Greed mode must not spawn Eden Boss 3-choice pedestals")
        assert(SaveManager.GetRelicData(eden, "eden").bossChoiceResolved == true)
    end,
}
