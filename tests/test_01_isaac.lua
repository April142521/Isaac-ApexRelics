local T = require("tests.mock_isaac")

local Q0_ID = 9001
local Q1_ID = 9002
local Q2_ID = 9003
local Q3_A_ID = 9004
local Q3_B_ID = 9005
local Q3_C_ID = 9008
local Q3_D_ID = 9009
local Q4_ID = 9006
local QUEST_ID = 9007

local function clearModules()
    package.loaded["scripts.items.normal.01_isaac"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.pool_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv()
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local PoolManager = require("scripts.core.pool_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local IsaacRelic = require("scripts.items.normal.01_isaac")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)
    Q5Vfx.Init(mod)
    PoolManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Q5Vfx = Q5Vfx,
        PoolManager = PoolManager,
    }
    IsaacRelic.Init(mod, ctx)

    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_D6, {
        Name = "The D6",
        Type = ItemType.ITEM_ACTIVE,
        Quality = 4,
        MaxCharges = 6,
    })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_ETERNAL_D6, {
        Name = "Eternal D6",
        Type = ItemType.ITEM_ACTIVE,
        Quality = 3,
        MaxCharges = 2,
    })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_BREAKFAST, {
        Name = "Breakfast",
        Quality = 0,
    })
    T.RegisterCollectibleConfig(Q0_ID, { Name = "Mock Q0", Quality = 0 })
    T.RegisterCollectibleConfig(Q1_ID, { Name = "Mock Q1", Quality = 1 })
    T.RegisterCollectibleConfig(Q2_ID, { Name = "Mock Q2", Quality = 2 })
    T.RegisterCollectibleConfig(Q3_A_ID, { Name = "Mock Q3 A", Quality = 3 })
    T.RegisterCollectibleConfig(Q3_B_ID, { Name = "Mock Q3 B", Quality = 3 })
    T.RegisterCollectibleConfig(Q3_C_ID, { Name = "Mock Q3 C", Quality = 3 })
    T.RegisterCollectibleConfig(Q3_D_ID, { Name = "Mock Q3 D", Quality = 3 })
    T.RegisterCollectibleConfig(Q4_ID, { Name = "Mock Q4", Quality = 4 })
    T.RegisterCollectibleConfig(QUEST_ID, { Name = "Mock Quest", Quality = 4, Tags = ItemConfig.TAG_QUEST })

    T.SetPoolItems(ItemPoolType.POOL_TREASURE, {
        CollectibleType.COLLECTIBLE_BREAKFAST,
        Q0_ID,
        Q1_ID,
        Q2_ID,
        Q3_A_ID,
        Q4_ID,
        QUEST_ID,
    })

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC, {
        activeItems = { [ActiveSlot.SLOT_PRIMARY] = CollectibleType.COLLECTIBLE_D6 },
        activeCharges = { [ActiveSlot.SLOT_PRIMARY] = 6 },
    })
    local genesis = Registry.GetByKey("isaac")
    player:AddCollectible(genesis.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        IsaacRelic = IsaacRelic,
        player = player,
        genesis = genesis,
    }
end

local function d6Reroll(player, pickup, targetSubType)
    local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_D6)
    T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
    local ok = pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, targetSubType, true, true, false)
    T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
    return ok
end

local function snapshotStats(player)
    return {
        damage = player.Damage,
        maxFireDelay = player.MaxFireDelay,
        luck = player.Luck,
        speed = player.MoveSpeed,
    }
end

local function anyStatImproved(before, after)
    return after.damage > before.damage
        or after.maxFireDelay < before.maxFireDelay
        or after.luck > before.luck
        or after.speed > before.speed
end

local function statsEqual(a, b)
    return a.damage == b.damage
        and a.maxFireDelay == b.maxFireDelay
        and a.luck == b.luck
        and a.speed == b.speed
end

local function resetBaseStatsAndEval(player)
    player.Damage = 3.5
    player.MaxFireDelay = 10
    player.Luck = 0
    player.MoveSpeed = 1.0
    player:AddCacheFlags(CacheFlag.CACHE_ALL)
    player:EvaluateItems()
end

return {
    test_active_reroll_d6_imprints_stat_and_raises_floor = function()
        local env = setupEnv()
        local player = env.player
        local before = snapshotStats(player)
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(300, 260), { seed = 42001 })

        d6Reroll(player, pickup, Q0_ID)
        resetBaseStatsAndEval(player)

        local after = snapshotStats(player)
        assert(anyStatImproved(before, after), "Expected permanent stat growth after D6 reroll")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pickup) == 1, "Expected pedestal quality floor == 1")
        assert(env.Compat.GetItemQuality(pickup.SubType) >= 1, "Expected Q0 target replaced with quality >= 1")
        assert(pickup.SubType ~= CollectibleType.COLLECTIBLE_BREAKFAST, "Should not replace with Breakfast")

        local data = env.SaveManager.GetRelicData(player, "isaac")
        assert(data.pedestals["42001"] ~= nil, "Expected string-keyed pedestal entry '42001'")
        assert(data.pedestals["42001"].rerolls == 1, "Expected rerolls == 1")
        assert(data.pedestals["42001"].imprints == 1, "Expected imprints == 1")
    end,

    test_all_active_reroll_sources_trigger_imprint = function()
        local env = setupEnv()
        local player = env.player

        -- Eternal D6
        local p1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(200, 260), { seed = 101 })
        local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_ETERNAL_D6)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_ETERNAL_D6, CollectibleType.COLLECTIBLE_ETERNAL_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        p1:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_ETERNAL_D6, CollectibleType.COLLECTIBLE_ETERNAL_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p1) == 1, "Eternal D6 should raise floor")

        -- Perthro (MC_PRE_USE_CARD -> Morph -> MC_USE_CARD)
        T.AdvanceFrames(1)
        local p2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(260, 260), { seed = 102 })
        T.FireCallback(ModCallbacks.MC_PRE_USE_CARD, Card.RUNE_PERTHRO, Card.RUNE_PERTHRO, player, 0)
        p2:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.RUNE_PERTHRO, Card.RUNE_PERTHRO, player, 0)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p2) == 1, "Perthro should raise floor")

        -- Dice Shard (MC_PRE_USE_CARD -> Morph -> MC_USE_CARD)
        T.AdvanceFrames(1)
        local p3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(320, 260), { seed = 103 })
        T.FireCallback(ModCallbacks.MC_PRE_USE_CARD, Card.CARD_DICE_SHARD, Card.CARD_DICE_SHARD, player, 0)
        p3:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.CARD_DICE_SHARD, Card.CARD_DICE_SHARD, player, 0)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p3) == 1, "Dice Shard should raise floor")

        -- Dice Shard window closes after MC_USE_CARD following morphed MC_PRE_USE_CARD
        local p3Passive = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(340, 260), { seed = 1030 })
        p3Passive:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p3Passive) == 0, "Post-USE_CARD passive morph must not trigger")

        -- Reroll / Restock Machine: Idle must NOT trigger, Prize MUST trigger
        T.AdvanceFrames(1)
        local slotSprite = Sprite()
        slotSprite:Play("Idle", true)
        local slot = Game():Spawn(EntityType.ENTITY_SLOT, SlotVariant.SHOP_RESTOCK_MACHINE, Vector(380, 260), Vector(0, 0), nil, 0)
        slot.GetSprite = function() return slotSprite end

        local p4 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(420, 260), { seed = 104 })
        p4:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p4) == 0, "Idle Restock Machine must not trigger")

        slotSprite:Play("Prize", true)
        local p4Target = (p4.SubType == Q1_ID) and Q2_ID or Q1_ID
        p4:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, p4Target, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p4) == 1, "Active Restock Machine (Prize) should raise floor")

        -- Dice Room (4-pip / 6-pip) when player stands on center die
        T.AdvanceFrames(1)
        slotSprite:Play("Idle", true)
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_DICE)
        local level = Game():GetLevel()
        local origDesc = level.GetCurrentRoomDesc
        level.GetCurrentRoomDesc = function()
            return { SafeGridIndex = 84, ListIndex = 84, Data = { Type = RoomType.ROOM_DICE, Subtype = 4 } }
        end
        player.Position = room:GetCenterPos()
        local p5 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(480, 260), { seed = 105 })
        p5:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p5) == 1, "4-pip Dice Room trigger should raise floor")
        level.GetCurrentRoomDesc = origDesc
    end,

    test_q3_q4_reroll_doubles_stat_gain_vs_q0_q2 = function()
        local env = setupEnv()
        local player = env.player
        local apply = env.IsaacRelic._Internal.ApplyRerollImprint

        local pQ2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(200, 200), { seed = 5001 })
        local pQ3 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q3_A_ID, Vector(260, 200), { seed = 5001 })

        local r1 = apply(player, pQ2, Q2_ID)
        assert(r1.applied == true and r1.multiplier == 1, "Expected 1x multiplier for Q2")
        local q2Delta = r1.delta

        -- Fresh env so seed 5001 reroll #1 picks the exact same stat
        env = setupEnv()
        player = env.player
        local r2 = env.IsaacRelic._Internal.ApplyRerollImprint(player, pQ3, Q3_A_ID)
        assert(r2.applied == true and r2.multiplier == 2, "Expected 2x multiplier for Q3")
        assert(r2.stat == r1.stat, "Expected deterministic stat selection for identical seed & reroll index")
        assert(math.abs(r2.delta - (q2Delta * 2)) < 1e-6, "Expected Q3 delta to be exactly 2x Q2 delta")

        -- Q4 also doubles
        env = setupEnv()
        player = env.player
        local pQ4 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q4_ID, Vector(260, 200), { seed = 5001 })
        local r3 = env.IsaacRelic._Internal.ApplyRerollImprint(player, pQ4, Q4_ID)
        assert(r3.applied == true and r3.multiplier == 2, "Expected 2x multiplier for Q4")
        assert(math.abs(r3.delta - (q2Delta * 2)) < 1e-6, "Expected Q4 delta to be exactly 2x Q2 delta")
    end,

    test_passive_cycling_and_d4_d100_spindown_do_not_trigger = function()
        local env = setupEnv()
        local player = env.player
        local before = snapshotStats(player)
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(300, 260), { seed = 6001 })

        -- Birthright 2-choice toggle / Glitched Crown 5-cycle / T. Isaac alternation (no active reroll window)
        for i = 1, 8 do
            T.AdvanceFrames(1)
            pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, (i % 2 == 0) and Q0_ID or Q1_ID, true, true, false)
        end

        -- Full-inventory rerolls (D4, D100) and Spindown Dice
        for _, itemId in ipairs({
            CollectibleType.COLLECTIBLE_D4,
            CollectibleType.COLLECTIBLE_D100,
            CollectibleType.COLLECTIBLE_SPINDOWN_DICE,
        }) do
            T.AdvanceFrames(1)
            local rng = player:GetCollectibleRNG(itemId)
            T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, itemId, itemId, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
            pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
            T.FireCallback(ModCallbacks.MC_USE_ITEM, itemId, itemId, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        end

        -- Cancelled D6 followed by frame advance must auto-expire
        T.AdvanceFrames(1)
        local d6Rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_D6)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, d6Rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.AdvanceFrames(1)
        pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, true, true, false)

        -- Cancelled D6 followed by room transition on same frame must auto-expire
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, d6Rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)

        -- Cancelled D6 overridden by D100 on the same frame must NOT trigger
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, d6Rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D100, CollectibleType.COLLECTIBLE_D100, d6Rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        pickup:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, true, true, false)

        resetBaseStatsAndEval(player)
        local after = snapshotStats(player)
        assert(statsEqual(before, after), "Passive cycling, D4/D100/Spindown, and cancelled D6 must not grant stats")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pickup) == 0, "Quality floor must remain 0")
        local data = env.SaveManager.GetRelicData(player, "isaac")
        assert(data.pedestals == nil or data.pedestals["6001"] == nil, "No pedestal entry should be created")
    end,

    test_anti_battery_farm_caps_imprints_at_4_per_pedestal = function()
        local env = setupEnv()
        local player = env.player
        local pA = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(280, 260), { seed = 77777 })
        local pB = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(360, 260), { seed = 88888 })

        for _ = 1, 4 do
            local target = (pA.SubType == Q0_ID) and Q1_ID or Q0_ID
            d6Reroll(player, pA, target)
        end
        resetBaseStatsAndEval(player)
        local statsAt4 = snapshotStats(player)

        local data = env.SaveManager.GetRelicData(player, "isaac")
        assert(data.pedestals["77777"].rerolls == 4, "Expected 4 rerolls after 4 uses")
        assert(data.pedestals["77777"].imprints == 4, "Expected 4 imprints after 4 uses")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pA) == 4, "Expected floor == 4")

        -- Rerolls 5 and 6 on the same pedestal must NOT add more imprints or stats
        d6Reroll(player, pA, (pA.SubType == Q4_ID) and Q3_A_ID or Q4_ID)
        d6Reroll(player, pA, (pA.SubType == Q4_ID) and Q3_A_ID or Q4_ID)
        resetBaseStatsAndEval(player)
        local statsAt6 = snapshotStats(player)

        assert(data.pedestals["77777"].rerolls == 6, "Expected 6 rerolls tracked")
        assert(data.pedestals["77777"].imprints == 4, "Expected imprints capped at 4 per pedestal")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pA) == 4, "Expected floor capped at 4")
        assert(statsEqual(statsAt4, statsAt6), "Rerolls 5 and 6 must not grant additional stats")

        -- Separate pedestal still imprints independently
        d6Reroll(player, pB, Q1_ID)
        resetBaseStatsAndEval(player)
        local statsAfterB = snapshotStats(player)
        assert(data.pedestals["88888"].imprints == 1, "Expected separate pedestal to imprint independently")
        assert(anyStatImproved(statsAt6, statsAfterB), "Expected separate pedestal to grant stats")
    end,

    test_pool_exhaustion_boss_pool_q3_max_steps_down_without_breakfast = function()
        local env = setupEnv()
        local player = env.player
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_BOSS)

        T.SetPoolItems(ItemPoolType.POOL_BOSS, {
            CollectibleType.COLLECTIBLE_BREAKFAST,
            Q0_ID,
            Q1_ID,
            Q2_ID,
            Q3_A_ID,
            Q3_B_ID,
            Q3_C_ID,
            Q3_D_ID,
            QUEST_ID,
            env.genesis.itemId,
        })

        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, Vector(320, 260), { seed = 91001 })
        for i = 1, 4 do
            d6Reroll(player, pickup, CollectibleType.COLLECTIBLE_BREAKFAST)
            local q = env.Compat.GetItemQuality(pickup.SubType)
            assert(pickup.SubType ~= CollectibleType.COLLECTIBLE_BREAKFAST, "Reroll " .. i .. " must not fall back to Breakfast")
            assert(pickup.SubType ~= QUEST_ID, "Reroll " .. i .. " must not select quest item")
            assert(not env.Registry.IsApexRelic(pickup.SubType), "Reroll " .. i .. " must not select Apex Relic")
            local expectedMin = math.min(3, i)
            assert(q >= expectedMin, "Reroll " .. i .. " expected quality >= " .. expectedMin .. ", got " .. q)
        end
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pickup) == 4, "Expected logical floor == 4")

        -- Completely exhausted pool (only quest / Apex / Breakfast) must terminate safely without crash
        T.SetPoolItems(ItemPoolType.POOL_BOSS, {
            CollectibleType.COLLECTIBLE_BREAKFAST,
            QUEST_ID,
            env.genesis.itemId,
        })
        local pEmpty = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, Vector(380, 260), { seed = 91002 })
        d6Reroll(player, pEmpty, Q0_ID)
        assert(not env.Registry.IsApexRelic(pEmpty.SubType), "Exhausted pool fallback must never produce Apex Relic")
        assert(pEmpty.SubType ~= QUEST_ID, "Exhausted pool fallback must never produce quest item")

        -- Apex Relic pedestal itself must never be modified or imprinted
        local pApex = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, env.genesis.itemId, Vector(260, 260), { seed = 91003 })
        pApex:GetData().ApexIsQ5 = true
        d6Reroll(player, pApex, Q0_ID)
        assert(pApex.SubType == env.genesis.itemId, "Apex Relic pedestal must not morph")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pApex) == 0, "Apex Relic pedestal must not imprint")
    end,

    test_no_hit_boss_clear_refunds_3_charges_and_hit_grants_0 = function()
        local env = setupEnv()
        local player = env.player
        local room = Game():GetRoom()

        -- Hitless Boss room clear: 0 -> 3
        room:SetType(RoomType.ROOM_BOSS)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:SetActiveCharge(0, ActiveSlot.SLOT_PRIMARY)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, nil, room:GetCenterPos())
        assert(player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 3, "Expected +3 charges on hitless Boss clear")

        -- Clamping to MaxCharges (6): 4 -> 6
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:SetActiveCharge(4, ActiveSlot.SLOT_PRIMARY)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, nil, room:GetCenterPos())
        assert(player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 6, "Expected charge clamped to MaxCharges (6)")

        -- DAMAGE_FAKE does NOT count as taking a hit
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:SetActiveCharge(0, ActiveSlot.SLOT_PRIMARY)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, DamageFlag.DAMAGE_FAKE, nil, 0)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, nil, room:GetCenterPos())
        assert(player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 3, "DAMAGE_FAKE must not cancel hitless Boss refund")

        -- Taking real damage in Boss room grants 0 charges
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:SetActiveCharge(0, ActiveSlot.SLOT_PRIMARY)
        T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, 1, 0, nil, 30)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, nil, room:GetCenterPos())
        assert(player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 0, "Expected 0 bonus charges after taking damage in Boss room")

        -- Hitless non-Boss room grants 0 charges
        room:SetType(RoomType.ROOM_DEFAULT)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:SetActiveCharge(0, ActiveSlot.SLOT_PRIMARY)
        T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, nil, nil, room:GetCenterPos())
        assert(player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 0, "Expected 0 bonus charges in non-Boss room")
    end,

    test_save_and_continue_json_roundtrip_preserves_pedestal_keys = function()
        local env = setupEnv()
        local player = env.player
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(320, 260), { seed = 42001 })

        for _ = 1, 4 do
            local target = (pickup.SubType == Q0_ID) and Q1_ID or Q0_ID
            d6Reroll(player, pickup, target)
        end
        resetBaseStatsAndEval(player)
        local beforeSaveStats = snapshotStats(player)

        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, 42001) == 4, "Expected floor == 4 after Save & Continue")
        local data = env.SaveManager.GetRelicData(player, "isaac")
        assert(data.pedestals["42001"] ~= nil and data.pedestals["42001"].imprints == 4, "Expected string key '42001' with imprints == 4 after reload")

        d6Reroll(player, pickup, (pickup.SubType == Q4_ID) and Q3_A_ID or Q4_ID)
        resetBaseStatsAndEval(player)
        local afterReloadStats = snapshotStats(player)
        assert(data.pedestals["42001"].imprints == 4, "Expected cap to remain enforced after Save & Continue")
        assert(statsEqual(beforeSaveStats, afterReloadStats), "Expected no extra stat gain after Save & Continue beyond cap 4")
    end,

    test_window_leaks_blocked_for_dice_room_restock_prize_and_empty_use_card = function()
        local env = setupEnv()
        local player = env.player
        local room = Game():GetRoom()
        local level = Game():GetLevel()

        -- 1) Empty-room MC_PRE_USE_CARD + MC_USE_CARD (and bare MC_USE_CARD) followed by passive cycle must NOT imprint
        T.FireCallback(ModCallbacks.MC_PRE_USE_CARD, Card.RUNE_PERTHRO, Card.RUNE_PERTHRO, player, 0)
        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.RUNE_PERTHRO, Card.RUNE_PERTHRO, player, 0)
        local pCard = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(200, 260), { seed = 2001 })
        pCard:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pCard) == 0, "Empty-room pre+use card must not leak into passive morph")

        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.CARD_DICE_SHARD, Card.CARD_DICE_SHARD, player, 0)
        pCard:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pCard) == 0, "Bare MC_USE_CARD under MC_PRE_USE_CARD profile must not leak")

        -- 2) Restock Machine: triggers only on transition frame into Prize, NOT later frames of Prize
        T.AdvanceFrames(1)
        local slotSprite = Sprite()
        slotSprite:Play("Idle", true)
        local slot = Game():Spawn(EntityType.ENTITY_SLOT, SlotVariant.SHOP_RESTOCK_MACHINE, Vector(380, 260), Vector(0, 0), nil, 0)
        slot.GetSprite = function() return slotSprite end
        local pSlot = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(420, 260), { seed = 2002 })

        slotSprite:Play("Prize", true)
        pSlot:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pSlot) == 1, "Initial Prize frame should imprint")

        -- Advance to later frame while animation stays "Prize"
        T.AdvanceFrames(1)
        slotSprite:Update()
        local pSlotNext = (pSlot.SubType == Q0_ID) and Q1_ID or Q0_ID
        pSlot:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, pSlotNext, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pSlot) == 1, "Later frame of Prize must not trigger passive cycle imprint")

        -- Already mid-Prize machine observed for the first time (frame >= 2) must not trigger
        local lateSprite = Sprite()
        lateSprite:Play("Prize", true)
        lateSprite:SetFrame("Prize", 3)
        local lateSlot = Game():Spawn(EntityType.ENTITY_SLOT, SlotVariant.SHOP_RESTOCK_MACHINE, Vector(360, 260), Vector(0, 0), nil, 0)
        lateSlot.GetSprite = function() return lateSprite end
        T.AdvanceFrames(1)
        local pLate = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(440, 260), { seed = 2003 })
        pLate:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pLate) == 0, "Mid-Prize frame >= 2 must not trigger imprint")

        -- 3) Dice Room latches after first trigger frame; standing on center later (or re-entering same frame) must NOT imprint
        T.AdvanceFrames(1)
        slotSprite:Play("Idle", true)
        lateSprite:Play("Idle", true)
        room:SetType(RoomType.ROOM_DICE)
        local origDesc = level.GetCurrentRoomDesc
        level.GetCurrentRoomDesc = function()
            return { SafeGridIndex = 84, ListIndex = 84, Data = { Type = RoomType.ROOM_DICE, Subtype = 4 } }
        end
        player.Position = room:GetCenterPos()
        local pDice = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(480, 260), { seed = 2004 })
        pDice:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pDice) == 1, "First Dice Room trigger frame should imprint")

        T.AdvanceFrames(1)
        pDice:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, (pDice.SubType == Q0_ID) and Q1_ID or Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pDice) == 1, "Passive cycle in already-used Dice Room must not imprint")

        -- Even on the same frame after leaving & re-entering the Dice Room, it stays consumed
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        pDice:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, (pDice.SubType == Q2_ID) and Q1_ID or Q2_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pDice) == 1, "Re-entered consumed Dice Room must not re-trigger")
        level.GetCurrentRoomDesc = origDesc
    end,

    test_floor_replacement_consumes_pool_skips_remove_on_and_owned = function()
        local env = setupEnv()
        local player = env.player
        player:AddCollectible(Q3_C_ID, 0, true)

        T.SetPoolItems(ItemPoolType.POOL_TREASURE, {
            { itemID = Q4_ID, weight = 0.1, removeOn = 0.1, isUnlocked = true },
            { itemID = Q3_C_ID, weight = 1.0, removeOn = 0.1, isUnlocked = true },
            { itemID = Q3_A_ID, weight = 1.0, removeOn = 0.1, isUnlocked = true },
            { itemID = Q3_B_ID, weight = 1.0, removeOn = 0.1, isUnlocked = true },
        })

        local p = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q1_ID, Vector(320, 260), { seed = 31001 })
        local picks = {}
        for i = 1, 2 do
            d6Reroll(player, p, CollectibleType.COLLECTIBLE_BREAKFAST)
            picks[i] = p.SubType
            assert(picks[i] ~= Q4_ID, "Entry with weight <= removeOn must be skipped")
            assert(picks[i] ~= Q3_C_ID, "Already-owned item must be skipped when unowned items exist")
        end
        assert(picks[1] ~= picks[2], "Two consecutive Q3/Q4-floor rerolls must not return the same pool item twice")
        assert((picks[1] == Q3_A_ID and picks[2] == Q3_B_ID) or (picks[1] == Q3_B_ID and picks[2] == Q3_A_ID),
            "Expected both distinct unowned Q3 items to be picked once each")
    end,

    test_cache_firedelay_improves_above_30_tps_and_clamps_at_minus_0_75 = function()
        local env = setupEnv()
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "isaac")
        data.stats = { damage = 0, firedelay = 0.5, luck = 0, speed = 0 }

        -- Incoming MaxFireDelay = -0.4 (50 TPS): must decrease toward -0.75, never clamp up to 0.0
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay < -0.4, "Expected MaxFireDelay to decrease below -0.4, got " .. tostring(player.MaxFireDelay))
        assert(player.MaxFireDelay >= -0.75, "Expected MaxFireDelay clamped at >= -0.75, got " .. tostring(player.MaxFireDelay))

        -- Extreme bonus must clamp cleanly at -0.75 (120 TPS)
        data.stats.firedelay = 500
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(math.abs(player.MaxFireDelay - (-0.75)) < 1e-6, "Expected MaxFireDelay clamped at -0.75, got " .. tostring(player.MaxFireDelay))

        -- Already beyond -0.75 (e.g. modded -0.8) must never be raised
        player.MaxFireDelay = -0.8
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay == -0.8, "Expected MaxFireDelay never raised above incoming -0.8, got " .. tostring(player.MaxFireDelay))
    end,

    test_d6_reroll_into_foreign_apex_relic_imprints_floors_and_sanitizes_with_3_elem_return = function()
        local env = setupEnv()
        local player = env.player
        local magDef = env.Registry.GetByKey("magdalene")
        local before = snapshotStats(player)

        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(300, 260), { seed = 55101 })

        -- Direct callback check verifies strict 3-element return table (zero trailing nil holes)
        local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_D6)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        local morphRet = T.FireCallback(
            ModCallbacks.MC_PRE_PICKUP_MORPH,
            pickup.Variant,
            pickup,
            EntityType.ENTITY_PICKUP,
            PickupVariant.PICKUP_COLLECTIBLE,
            magDef.itemId,
            true,
            true,
            false
        )
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_D6, CollectibleType.COLLECTIBLE_D6, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)

        assert(type(morphRet) == "table", "Expected table replacement from MC_PRE_PICKUP_MORPH on foreign Apex roll")
        assert(#morphRet == 3 and morphRet[4] == nil and morphRet[5] == nil and morphRet[6] == nil,
            "MC_PRE_PICKUP_MORPH must return strict 3-element table without trailing nil holes")
        assert(not env.Registry.IsApexRelic(morphRet[3]), "Foreign Apex Relic must be sanitized away")
        assert(env.Compat.GetItemQuality(morphRet[3]) >= 1, "Sanitized replacement must still enforce quality floor >= 1")

        resetBaseStatsAndEval(player)
        local after = snapshotStats(player)
        assert(anyStatImproved(before, after), "Genesis Die must STILL imprint permanent stats when D6 rolls into foreign Apex Relic")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pickup) == 1, "Quality floor must advance to 1")

        -- End-to-end Morph through EntityPickup:Morph also sanitizes, imprints, and applies quality floor >= 2
        d6Reroll(player, pickup, magDef.itemId)
        assert(not env.Registry.IsApexRelic(pickup.SubType), "Foreign Apex Relic must never land on pedestal")
        assert(env.Compat.GetItemQuality(pickup.SubType) >= 2, "Second D6 reroll must enforce quality floor >= 2")
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pickup) == 2, "Quality floor must advance to 2")
    end,

    test_real_dice_floor_effect_0_indexed_subtypes_and_distance = function()
        local env = setupEnv()
        local player = env.player
        local room = Game():GetRoom()
        local level = Game():GetLevel()
        room:SetType(RoomType.ROOM_DICE)

        -- Simulate real room XML where desc.Data.Subtype is 0 and Dice Room pip lives on DICE_FLOOR.SubType (0-indexed)
        local roomIdx = 84
        local origDesc = level.GetCurrentRoomDesc
        level.GetCurrentRoomDesc = function()
            return { SafeGridIndex = roomIdx, ListIndex = roomIdx, Data = { Type = RoomType.ROOM_DICE, Subtype = 0 } }
        end

        local dicePos = Vector(320, 280)

        -- 1-pip (SubType=0), 2-pip (1), 3-pip (2), 5-pip (4) must ALL be rejected
        for _, badSub in ipairs({ 0, 1, 2, 4 }) do
            T.ClearRoomEntities()
            roomIdx = roomIdx + 1
            T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
            local eff = Game():Spawn(EntityType.ENTITY_EFFECT, EffectVariant.DICE_FLOOR, dicePos, Vector(0, 0), nil, badSub)
            player.Position = dicePos
            local p = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(420, 280), { seed = 61000 + badSub })
            p:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
            assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p) == 0,
                "DICE_FLOOR SubType=" .. tostring(badSub) .. " must NOT trigger Genesis Die")
            eff:Remove()
        end

        -- 4-pip (SubType=3): out of range (>75) rejected, within range (<=75) accepted
        T.ClearRoomEntities()
        roomIdx = roomIdx + 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local eff4 = Game():Spawn(EntityType.ENTITY_EFFECT, EffectVariant.DICE_FLOOR, dicePos, Vector(0, 0), nil, 3)
        player.Position = Vector(dicePos.X + 90, dicePos.Y)
        local pFar = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(420, 280), { seed = 61100 })
        pFar:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pFar) == 0, "Player >75 away from DICE_FLOOR must not trigger")

        player.Position = Vector(dicePos.X + 60, dicePos.Y)
        local p4 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(440, 280), { seed = 61101 })
        p4:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p4) == 1, "4-pip DICE_FLOOR (SubType=3) within 75 must trigger")
        eff4:Remove()

        -- 6-pip (SubType=5): accepted within 75
        T.ClearRoomEntities()
        roomIdx = roomIdx + 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local eff6 = Game():Spawn(EntityType.ENTITY_EFFECT, EffectVariant.DICE_FLOOR, dicePos, Vector(0, 0), nil, 5)
        player.Position = Vector(dicePos.X + 70, dicePos.Y)
        local p6 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(440, 280), { seed = 61102 })
        p6:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, p6) == 1, "6-pip DICE_FLOOR (SubType=5) within 75 must trigger")
        eff6:Remove()

        -- Spent 4-pip DICE_FLOOR ("Used") must be rejected
        T.ClearRoomEntities()
        roomIdx = roomIdx + 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local effSpent = Game():Spawn(EntityType.ENTITY_EFFECT, EffectVariant.DICE_FLOOR, dicePos, Vector(0, 0), nil, 3)
        effSpent:GetSprite():Play("Used", true)
        player.Position = dicePos
        local pSpent = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Q2_ID, Vector(440, 280), { seed = 61103 })
        pSpent:Morph(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE, Q0_ID, true, true, false)
        assert(env.IsaacRelic._Internal.GetPedestalQualityFloor(player, pSpent) == 0, "Spent DICE_FLOOR must be rejected")

        level.GetCurrentRoomDesc = origDesc
    end,
}
