local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.pool_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.30_t_keeper"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local PoolManager = require("scripts.core.pool_manager")
    local Utils = require("scripts.core.utils")
    local BlackCard = require("scripts.items.tainted.30_t_keeper")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTKeeper", 1)
    SaveManager.Init(mod)
    PoolManager.Init(mod)
    BlackCard.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        PoolManager = PoolManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, PoolManager, Utils, BlackCard
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-3)
end

return {
    test_non_holder_ignored_and_no_save_bloat = function()
        local _, _, _, SaveManager = setup()
        T.RegisterCollectibleConfig(301, { Name = "ShopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
        T.SetPoolItems(ItemPoolType.POOL_SHOP, { 301 })

        local p = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { coins = 50, damage = 4.0, maxFireDelay = 10 })
        local item = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 301, Vector(300, 260), { price = 15 })
        T.TriggerShopPurchase(item, p, 15)
        assert(p:GetNumCoins() == 50, "Non-holder must not receive cashback")

        Game():GetRoom():SetType(RoomType.ROOM_SHOP)
        local before = #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local after = #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        assert(after == before, "Non-holder must not spawn extra shop pedestal")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_keeper == nil)
    end,

    test_shop_purchase_compounds_stats_cashback_and_persists_continue = function()
        local _, _, Registry, SaveManager = setup()
        local def = Registry.GetByKey("t_keeper")
        local p = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { coins = 20, damage = 10.0, maxFireDelay = 10, seed = 4242 })
        p:AddCollectible(def.itemId, 0, true)

        -- Free or heart deal (moneySpent <= 0) must NOT compound stats or grant cashback
        local freeItem = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 260), { price = 0 })
        T.TriggerShopPurchase(freeItem, p, 0)
        assert(p:GetNumCoins() == 20, "Zero-coin purchase must not refund coins")
        local rData = SaveManager.GetRelicData(p, "t_keeper")
        assert((rData.purchaseCount or 0) == 0, "Zero-coin purchase must not increment purchaseCount")

        -- Buy 20 paid items (15 coins each): verify compounding stats and cashback triggers (both half and full)
        local halfHits = 0
        local fullHits = 0
        for i = 1, 20 do
            p._coins = 10
            local pk = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 260), { price = 15 })
            T.TriggerShopPurchase(pk, p, 15)
            local gained = p:GetNumCoins() - 10
            assert(gained == 0 or gained == 8 or gained == 15,
                "Cashback on 15c item must be 0, 8 (half), or 15 (full), got " .. tostring(gained))
            if gained == 8 then halfHits = halfHits + 1 end
            if gained == 15 then fullHits = fullHits + 1 end
        end
        assert(rData.purchaseCount == 20, "Expected 20 purchases recorded, got " .. tostring(rData.purchaseCount))
        assert(halfHits + fullHits > 0, "Expected at least one 35% cashback proc across 20 purchases")

        -- 20 purchases -> +100% damage (10 * 2.0 = 20.0) and +4.0 flat TPS
        p.Damage = 10.0
        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 20.0, 1e-2), "Expected 20 purchases -> 2.0x damage (20.0), got " .. tostring(p.Damage))
        local expectedTps = (30.0 / 11.0) + 4.0
        local expectedDelay = (30.0 / expectedTps) - 1.0
        assert(approxEqual(p.MaxFireDelay, expectedDelay, 1e-2), "Expected +4.0 flat TPS from 20 purchases")

        -- Save & Continue preserves purchaseCount and reconciles stats
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        p.Damage = 10.0
        p.MaxFireDelay = 10.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.Damage, 20.0, 1e-2), "Expected purchase stats reconciled after Continue")
    end,

    test_extra_high_tier_shop_pedestal_once_per_shop_and_skipped_in_greed = function()
        local _, Compat, Registry = setup()
        T.RegisterCollectibleConfig(311, { Name = "LowShopQ1", Quality = 1, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(312, { Name = "HighShopQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(313, { Name = "HighShopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
        T.SetPoolItems(ItemPoolType.POOL_SHOP, { 311, 312, 313 })

        local def = Registry.GetByKey("t_keeper")
        local p = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B)
        p:AddCollectible(def.itemId, 0, true)

        -- Entering shop spawns 1 extra high-tier priced pedestal
        Game():GetRoom():SetType(RoomType.ROOM_SHOP)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local pedestals = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        assert(#pedestals == 1, "Expected 1 extra high-tier shop pedestal, got " .. tostring(#pedestals))
        local extra = pedestals[1]
        assert(extra.SubType == 312 or extra.SubType == 313, "Expected Q3-Q4 shop item, got " .. tostring(extra.SubType))
        assert(Compat.GetItemQuality(extra.SubType) >= 3)
        assert(not Registry.IsApexRelic(extra.SubType))
        assert(extra.Price == 15, "Expected extra pedestal priced at 15 coins, got " .. tostring(extra.Price))
        assert(extra.AutoUpdatePrice == false, "Expected AutoUpdatePrice == false to prevent price reset")
        assert(extra.ShopItemId == -1, "Expected standalone ShopItemId == -1")

        -- Re-entering same shop must NOT spawn another pedestal
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) == 1,
            "Re-entering same shop must not duplicate extra pedestal")

        -- Greed mode skips extra shop pedestal
        T.SetGreedMode(true)
        Game():GetLevel():ChangeRoom(99)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) == 1,
            "Greed mode must not spawn extra shop pedestal")
    end,

    test_timed_coin_upgrade_and_five_coin_6_shot_golden_barrage = function()
        local _, _, Registry, _, _, _, BlackCard = setup()
        local def = Registry.GetByKey("t_keeper")
        local p = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { damage = 5.0, seed = 1337 })
        p:AddCollectible(def.itemId, 0, true)

        -- Untimed coin must never upgrade
        local untimed = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(200, 260), { timeout = -1 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COIN, untimed)
        assert(untimed.SubType == CoinSubType.COIN_PENNY, "Untimed penny must not upgrade")

        -- Timed enemy pennies upgrade at high probability while preserving Timeout > 0
        local upgradedCount = 0
        for i = 1, 25 do
            local timed = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(220 + i, 260), { timeout = 90 })
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COIN, timed)
            if timed.SubType == CoinSubType.COIN_NICKEL or timed.SubType == CoinSubType.COIN_LUCKYPENNY or timed.SubType == CoinSubType.COIN_DIME then
                upgradedCount = upgradedCount + 1
                assert(timed.Timeout > 0, "Upgraded timed coin must preserve Timeout > 0")
            end
        end
        assert(upgradedCount > 0, "Expected timed enemy pennies to upgrade into Nickel/Lucky/Dime")

        -- Collect 5 distinct timed enemy coins (duplicate collision on same coin must count only once)
        for i = 1, 5 do
            local c = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(300, 280), { timeout = 80 })
            T.TriggerPickupCollision(c, p, false)
            if i == 1 then
                T.TriggerPickupCollision(c, p, false) -- duplicate collision on same coin
                assert(BlackCard.GetTimedCoinStreak(p) == 1, "Same coin must not double-count timed streak")
            end
        end
        assert(BlackCard.IsGoldenBarrageActive(p) == true, "Collecting 5 timed coins must activate 5s Golden Rain Barrage")

        -- Firing a 4-shot fan on the same frame upgrades tears and adds exactly +2 flanking golden tears (6-shot total)
        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        local t1 = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 5.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t1)
        local t2 = T.SpawnTear(p.Position, Vector(10, 1), p, { damage = 5.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t2)

        assert(t1.Variant == TearVariant.COIN, "Golden Barrage must turn fired tears into TearVariant.COIN")
        assert(t1:HasTearFlags(TearFlags.TEAR_PIERCING), "Golden Barrage tears must gain TEAR_PIERCING")
        assert(t1:HasTearFlags(TearFlags.TEAR_GREED_COIN), "Golden Barrage tears must gain TEAR_GREED_COIN")

        local allTears = Isaac.FindByType(EntityType.ENTITY_TEAR)
        -- 2 manually spawned + exactly 2 extra flanking tears spawned once for the volley frame = 4
        assert(#allTears - tearsBefore == 4, "Expected exactly +2 extra flanking tears per volley frame, got " .. tostring(#allTears - tearsBefore - 2))
        local extraCount = 0
        for _, t in ipairs(allTears) do
            if t:GetData().ApexGoldenBarrageExtra == true then
                extraCount = extraCount + 1
                assert(t.Height == -23.75, "Extra golden tear must be airborne Height == -23.75")
                assert(t.Variant == TearVariant.COIN and t:HasTearFlags(TearFlags.TEAR_PIERCING))
            end
        end
        assert(extraCount == 2, "Expected 2 tagged flanking golden tears, got " .. tostring(extraCount))

        -- Barrage expires cleanly after 150 frames
        T.AdvanceFrames(155)
        assert(BlackCard.IsGoldenBarrageActive(p) == false, "Golden Barrage must expire after 5s (150 frames)")
    end,

    test_continue_in_shop_no_duplicate_pedestal_weight_filter_wait_guard_and_aim_spread = function()
        local _, _, Registry = setup()
        T.RegisterCollectibleConfig(321, { Name = "RemovedShopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(322, { Name = "LockedShopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(323, { Name = "ValidShopQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
        -- Only 323 is actually available (weight > 0 and isUnlocked == true)
        T.SetPoolItems(ItemPoolType.POOL_SHOP, {
            { itemID = 321, weight = 0.0, isUnlocked = true },
            { itemID = 322, weight = 1.0, isUnlocked = false },
            { itemID = 323, weight = 1.0, isUnlocked = true },
        })

        local def = Registry.GetByKey("t_keeper")
        local p = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { damage = 5.0 })
        p:AddCollectible(def.itemId, 0, true)

        -- Enter shop -> spawns ValidShopQ3(323) once
        Game():GetRoom():SetType(RoomType.ROOM_SHOP)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local peds = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE)
        assert(#peds == 1 and peds[1].SubType == 323,
            "Extra shop slot must skip weight=0/locked items and pick 323, got " .. tostring(peds[1] and peds[1].SubType))

        -- Real Save & Continue inside the Shop fires: MC_PRE_GAME_EXIT -> MC_POST_NEW_ROOM -> MC_POST_GAME_STARTED(true)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) == 1,
            "Save & Continue inside a Shop must NEVER spawn a duplicate extra Q3-Q4 pedestal!")

        -- R Key clears visitedShops so a new Shop on the same floor/roomIdx spawns a fresh pedestal
        p:UseActiveItem(CollectibleType.COLLECTIBLE_R_KEY, 0, ActiveSlot.SLOT_PRIMARY)
        T.ClearRoomEntities()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE) == 1,
            "After R Key, entering Shop must spawn a fresh extra pedestal")

        -- Timed coin with Wait > 0 (uncollectable bounce) must NOT increment streak
        local bouncing = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(300, 280), { timeout = 80, wait = 10 })
        T.TriggerPickupCollision(bouncing, p, false)
        assert(require("scripts.items.tainted.30_t_keeper").GetTimedCoinStreak(p) == 0,
            "Bouncing timed coin (Wait > 0) must not count until collectable")

        -- Symmetric aim-anchored 6-shot preserves TearFlags
        for _ = 1, 5 do
            local c = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(300, 280), { timeout = 80, wait = 0 })
            T.TriggerPickupCollision(c, p, false)
        end
        p:SetAimDirection(Vector(1, 0))
        local angledTear = T.SpawnTear(p.Position, Vector(10, 4), p, { damage = 5.0, tearFlags = TearFlags.TEAR_HOMING })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, angledTear)
        local extras = {}
        for _, t in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
            if t:GetData().ApexGoldenBarrageExtra == true then
                extras[#extras + 1] = t
            end
        end
        assert(#extras == 2)
        assert(extras[1]:HasTearFlags(TearFlags.TEAR_HOMING) and extras[2]:HasTearFlags(TearFlags.TEAR_HOMING),
            "Flanking golden barrage tears must copy fired tear's TearFlags")
        assert(extras[1].Velocity.Y * extras[2].Velocity.Y < 0,
            "Flanking golden barrage tears must fan symmetrically on opposite sides of aim direction")
    end,
}
