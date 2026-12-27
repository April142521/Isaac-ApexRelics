local T = require("tests.mock_isaac")

local QUEST_ITEM_ID = 9301

local function clearModules()
    package.loaded["scripts.items.tainted.20_t_cain"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv()
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local Crucible = require("scripts.items.tainted.20_t_cain")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)
    Q5Vfx.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Q5Vfx = Q5Vfx,
    }
    Crucible.Init(mod, ctx)

    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SACRED_HEART, {
        Name = "Sacred Heart",
        Quality = 4,
        Type = ItemType.ITEM_PASSIVE,
    })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_POLYPHEMUS, {
        Name = "Polyphemus",
        Quality = 4,
        Type = ItemType.ITEM_PASSIVE,
    })
    T.RegisterCollectibleConfig(QUEST_ITEM_ID, {
        Name = "Mock Quest Item",
        Quality = 4,
        Type = ItemType.ITEM_PASSIVE,
        Tags = ItemConfig.TAG_QUEST,
    })

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local player = T.CreatePlayer(PlayerType.PLAYER_CAIN_B, {
        position = Vector(320, 280),
        damage = 3.5,
        maxFireDelay = 10,
        luck = 0,
        activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING },
    })
    local relic = Registry.GetByKey("t_cain")
    player:AddCollectible(relic.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Crucible = Crucible,
        player = player,
        relic = relic,
    }
end

local function resetBaseStatsAndEval(player)
    player.Damage = 3.5
    player.MaxFireDelay = 10
    player.Luck = 0
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK)
    player:EvaluateItems()
end

local function makeRng(seed)
    local r = RNG()
    r:SetSeed(seed, 35)
    return r
end

local function findBonusPickups()
    local out = {}
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP)) do
        local data = ent:GetData()
        if data and data.ApexCrucibleBonus == true then
            out[#out + 1] = ent
        end
    end
    return out
end

local function fireBagPreUse(player, rng)
    T.FireCallback(
        ModCallbacks.MC_PRE_USE_ITEM,
        CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING,
        CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING,
        rng or makeRng(1234),
        player,
        0,
        ActiveSlot.SLOT_POCKET,
        0
    )
end

local function fireBagUse(player, rng)
    T.FireCallback(
        ModCallbacks.MC_USE_ITEM,
        CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING,
        CollectibleType.COLLECTIBLE_BAG_OF_CRAFTING,
        rng or makeRng(1234),
        player,
        0,
        ActiveSlot.SLOT_POCKET,
        0
    )
end

return {
    test_module_contract_and_quest_tag = function()
        local env = setupEnv()
        local cfg = Isaac.GetItemConfig():GetCollectible(env.relic.itemId)
        assert(cfg ~= nil, "Expected ItemConfig entry for Philosopher's Crucible")
        assert((cfg.Tags & ItemConfig.TAG_QUEST) ~= 0, "Philosopher's Crucible must carry TAG_QUEST")
        assert(env.Crucible.Key == "t_cain", "Expected module Key == 't_cain'")
        assert(type(env.Crucible.Init) == "function", "Expected Init function")
        assert(type(env.Crucible._Internal) == "table", "Expected _Internal export table")
        assert(type(env.Crucible._Internal.TryTransmuteGroundPickup) == "function", "Expected TryTransmuteGroundPickup")
        assert(type(env.Crucible._Internal.EvaluateOverclockCraft) == "function", "Expected EvaluateOverclockCraft")
    end,

    test_ground_sweep_transmutes_all_eligible_low_tier_pickups = function()
        local env = setupEnv()
        local tryTransmute = env.Crucible._Internal.TryTransmuteGroundPickup

        local cases = {
            {
                name = "HEART_FULL -> HEART_SOUL",
                variant = PickupVariant.PICKUP_HEART,
                subType = HeartSubType.HEART_FULL,
                allowed = { [HeartSubType.HEART_SOUL] = true },
            },
            {
                name = "HEART_HALF -> HEART_SOUL",
                variant = PickupVariant.PICKUP_HEART,
                subType = HeartSubType.HEART_HALF,
                allowed = { [HeartSubType.HEART_SOUL] = true },
            },
            {
                name = "COIN_PENNY -> COIN_NICKEL or COIN_LUCKYPENNY",
                variant = PickupVariant.PICKUP_COIN,
                subType = CoinSubType.COIN_PENNY,
                allowed = { [CoinSubType.COIN_NICKEL] = true, [CoinSubType.COIN_LUCKYPENNY] = true },
            },
            {
                name = "KEY_NORMAL -> KEY_GOLDEN",
                variant = PickupVariant.PICKUP_KEY,
                subType = KeySubType.KEY_NORMAL,
                allowed = { [KeySubType.KEY_GOLDEN] = true },
            },
            {
                name = "BOMB_NORMAL -> BOMB_GOLDEN",
                variant = PickupVariant.PICKUP_BOMB,
                subType = BombSubType.BOMB_NORMAL,
                allowed = { [BombSubType.BOMB_GOLDEN] = true },
            },
        }

        for _, spec in ipairs(cases) do
            local succeeded = false
            for seed = 1, 200 do
                local pickup = T.SpawnPickup(spec.variant, spec.subType, Vector(330, 280), { price = 0 })
                local ok = tryTransmute(pickup, makeRng(seed * 97 + 13))
                assert(pickup:GetData().ApexTransmuted == true, spec.name .. ": evaluated pickup must always be marked ApexTransmuted")
                if ok then
                    assert(pickup.Variant == spec.variant, spec.name .. ": variant must remain unchanged")
                    assert(spec.allowed[pickup.SubType] == true, spec.name .. ": unexpected target SubType " .. tostring(pickup.SubType))
                    succeeded = true
                    break
                else
                    assert(pickup.SubType == spec.subType, spec.name .. ": failed roll must keep original SubType")
                end
            end
            assert(succeeded, "Expected at least one successful transmutation within 200 seeds for " .. spec.name)
        end
    end,

    test_ground_sweep_one_shot_guard_and_skips_priced_or_collectible = function()
        local env = setupEnv()
        local player = env.player
        local tryTransmute = env.Crucible._Internal.TryTransmuteGroundPickup

        -- Verify a failed roll still sets ApexTransmuted and blocks any future re-roll.
        local failedPickup = nil
        local failedSeed = nil
        for seed = 1, 200 do
            local candidate = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(330, 280), { price = 0 })
            local ok = tryTransmute(candidate, makeRng(seed * 31 + 7))
            if not ok then
                failedPickup = candidate
                failedSeed = seed
                break
            end
        end
        assert(failedPickup ~= nil, "Expected to find at least one failing seed to verify one-shot guard")
        assert(failedPickup:GetData().ApexTransmuted == true, "Failed transmutation must mark ApexTransmuted = true")
        assert(failedPickup.SubType == CoinSubType.COIN_PENNY, "Failed roll must not alter SubType")

        for retrySeed = 1, 200 do
            assert(tryTransmute(failedPickup, makeRng(retrySeed * 19 + 3)) == false,
                "Already-evaluated pickup must never re-roll (failedSeed=" .. tostring(failedSeed) .. ")")
        end
        assert(failedPickup.SubType == CoinSubType.COIN_PENNY, "Blocked pickup must keep original SubType")

        -- Verify bag swing automatically scans eligible nearby pickups while skipping priced, collectibles, and distant ones.
        local shopHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, Vector(335, 280), { price = 5 })
        local devilCoin = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(335, 285), { price = -1 })
        local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, Vector(330, 275), { price = 0 })
        local farKey = T.SpawnPickup(PickupVariant.PICKUP_KEY, KeySubType.KEY_NORMAL, Vector(550, 280), { price = 0 })
        local nearBomb = T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_NORMAL, Vector(340, 280), { price = 0 })

        fireBagUse(player, makeRng(42))

        assert(shopHeart:GetData().ApexTransmuted == nil and shopHeart.SubType == HeartSubType.HEART_FULL,
            "Priced shop pickup must never be touched")
        assert(devilCoin:GetData().ApexTransmuted == nil and devilCoin.SubType == CoinSubType.COIN_PENNY,
            "Negative-priced pickup must never be touched")
        assert(pedestal:GetData().ApexTransmuted == nil and pedestal.SubType == CollectibleType.COLLECTIBLE_SACRED_HEART,
            "Collectible pedestal must never be touched")
        assert(farKey:GetData().ApexTransmuted == nil and farKey.SubType == KeySubType.KEY_NORMAL,
            "Pickup outside sweep radius must not be touched")
        assert(nearBomb:GetData().ApexTransmuted == true,
            "Nearby eligible unpriced ground pickup must be evaluated during Bag of Crafting swing")
    end,

    test_ground_sweep_morph_cancellation_still_marks_transmuted = function()
        local env = setupEnv()
        local tryTransmute = env.Crucible._Internal.TryTransmuteGroundPickup
        local mod = env.mod

        local morphCalled = false
        local cancelMorph = function()
            morphCalled = true
            return false
        end
        mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, cancelMorph)

        for seed = 1, 200 do
            local key = T.SpawnPickup(PickupVariant.PICKUP_KEY, KeySubType.KEY_NORMAL, Vector(330, 280), { price = 0 })
            local ok = tryTransmute(key, makeRng(seed * 53 + 11))
            assert(ok == false, "Cancelled morph must report false")
            assert(key.SubType == KeySubType.KEY_NORMAL, "Cancelled morph must keep original SubType")
            assert(key:GetData().ApexTransmuted == true, "Even cancelled morph must set ApexTransmuted = true")
            if morphCalled then
                break
            end
        end
        assert(morphCalled, "Expected at least one seed to pass roll and hit MC_PRE_PICKUP_MORPH cancellation")
        mod:RemoveCallback(ModCallbacks.MC_PRE_PICKUP_MORPH, cancelMorph)
    end,

    test_lossless_overclock_preserves_crafted_item_and_scales_stats = function()
        local env = setupEnv()
        local player = env.player
        local eval = env.Crucible._Internal.EvaluateOverclockCraft
        local isaacRelic = env.Registry.GetByKey("isaac")

        -- Zero rare weight must not apply.
        player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
        local zeroRes = eval(player, CollectibleType.COLLECTIBLE_SACRED_HEART, 0, makeRng(7))
        assert(zeroRes.applied == false, "rareWeight=0 must not apply Overclock Alchemy")
        assert(zeroRes.bonusDropped == false, "rareWeight=0 must not drop bonus pickups")
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART), "Sacred Heart must remain intact")

        -- Reject quest items, Apex relics, and puppet players.
        assert(eval(player, QUEST_ITEM_ID, 6, makeRng(7)).applied == false, "Quest items must be skipped")
        assert(eval(player, isaacRelic.itemId, 6, makeRng(7)).applied == false, "Apex relics must be skipped")
        local puppet = T.CreatePlayer(PlayerType.PLAYER_CAIN_B, { parent = player })
        puppet:AddCollectible(env.relic.itemId, 0, true)
        assert(eval(puppet, CollectibleType.COLLECTIBLE_POLYPHEMUS, 6, makeRng(7)).applied == false, "Puppet player must be skipped")

        -- Low rare weight (2): applies stats, preserves Sacred Heart, no bonus pickup drop.
        local resLow = eval(player, CollectibleType.COLLECTIBLE_SACRED_HEART, 2, makeRng(99))
        assert(resLow.applied == true, "Expected applied=true for rareWeight=2")
        assert(resLow.craftedItemId == CollectibleType.COLLECTIBLE_SACRED_HEART, "Expected craftedItemId echoed")
        assert(resLow.rareWeight == 2, "Expected rareWeight=2")
        assert(resLow.bonusDropped == false and resLow.bonusCount == 0, "Weight below HIGH_WEIGHT_THRESHOLD must not drop bonus pickups")
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART) and player:GetCollectibleNum(CollectibleType.COLLECTIBLE_SACRED_HEART) == 1,
            "Crafted Sacred Heart must remain completely intact in inventory")

        resetBaseStatsAndEval(player)
        local dmgLow, delayLow, luckLow = player.Damage, player.MaxFireDelay, player.Luck
        assert(dmgLow > 3.5, "Expected permanent damage gain from Overclock Alchemy")
        assert(delayLow < 10, "Expected permanent fire delay improvement from Overclock Alchemy")
        assert(luckLow > 0, "Expected permanent luck gain from Overclock Alchemy")

        -- Higher rare weight (6): scales further and preserves Polyphemus intact.
        player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)
        local resHigh = eval(player, CollectibleType.COLLECTIBLE_POLYPHEMUS, 6, makeRng(101))
        assert(resHigh.applied == true, "Expected applied=true for rareWeight=6")
        assert(resHigh.craftedItemId == CollectibleType.COLLECTIBLE_POLYPHEMUS, "Expected Polyphemus echoed")
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS) and player:GetCollectibleNum(CollectibleType.COLLECTIBLE_POLYPHEMUS) == 1,
            "Crafted Polyphemus must remain intact")
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART),
            "Earlier Sacred Heart must remain intact")

        resetBaseStatsAndEval(player)
        assert(player.Damage - dmgLow > dmgLow - 3.5, "Higher rare weight must grant proportionally more damage")
        assert(player.MaxFireDelay < delayLow, "Higher rare weight must further improve fire delay")
        assert(player.Luck - luckLow > luckLow, "Higher rare weight must grant proportionally more luck")
    end,

    test_overclock_high_weight_spawns_bonus_high_tier_pickups = function()
        local env = setupEnv()
        local player = env.player
        local eval = env.Crucible._Internal.EvaluateOverclockCraft
        local room = Game():GetRoom()

        local freePosCalled = false
        local origFindFree = room.FindFreePickupSpawnPosition
        room.FindFreePickupSpawnPosition = function(self, pos, initialStep, avoidActive)
            freePosCalled = true
            return origFindFree(self, pos, initialStep, avoidActive)
        end

        player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
        local res = eval(player, CollectibleType.COLLECTIBLE_SACRED_HEART, 8, makeRng(2026))
        assert(res.applied == true, "Expected applied=true for rareWeight=8")
        assert(res.bonusDropped == true, "Expected bonusDropped=true at rareWeight=8")
        assert(res.bonusCount >= 1 and res.bonusCount <= 2, "Expected 1-2 bonus pickups spawned, got " .. tostring(res.bonusCount))
        assert(freePosCalled == true, "Expected room:FindFreePickupSpawnPosition to be used")
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART), "Sacred Heart must remain intact after bonus drop")

        local bonuses = findBonusPickups()
        assert(#bonuses == res.bonusCount, "Expected spawned bonus entities to match bonusCount")
        for _, p in ipairs(bonuses) do
            assert(p.Variant == PickupVariant.PICKUP_HEART
                or p.Variant == PickupVariant.PICKUP_COIN
                or p.Variant == PickupVariant.PICKUP_KEY
                or p.Variant == PickupVariant.PICKUP_BOMB,
                "Bonus pickup must be a high-tier consumable pickup")
        end

        room.FindFreePickupSpawnPosition = origFindFree
    end,

    test_overclock_firedelay_tps_clamp_and_save_continue_persistence = function()
        local env = setupEnv()
        local player = env.player
        local eval = env.Crucible._Internal.EvaluateOverclockCraft

        player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
        eval(player, CollectibleType.COLLECTIBLE_SACRED_HEART, 5, makeRng(77))
        resetBaseStatsAndEval(player)
        local savedDamage, savedDelay, savedLuck = player.Damage, player.MaxFireDelay, player.Luck

        -- Save & Continue round-trip
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local data = env.SaveManager.GetRelicData(player, "t_cain")
        assert(data.overclockCount == 1, "Expected overclockCount=1 persisted across Save & Continue")
        assert(data.totalRareWeight == 5, "Expected totalRareWeight=5 persisted across Save & Continue")

        resetBaseStatsAndEval(player)
        assert(math.abs(player.Damage - savedDamage) < 1e-6, "Damage must persist across Save & Continue")
        assert(math.abs(player.MaxFireDelay - savedDelay) < 1e-6, "MaxFireDelay must persist across Save & Continue")
        assert(math.abs(player.Luck - savedLuck) < 1e-6, "Luck must persist across Save & Continue")

        -- TPS-based fire delay above 30 TPS clamps at -0.75 and never raises incoming -0.8.
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay < -0.4 and player.MaxFireDelay >= -0.75,
            "Expected MaxFireDelay between -0.75 and -0.4, got " .. tostring(player.MaxFireDelay))

        data.stats.firedelay = 500
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(math.abs(player.MaxFireDelay - (-0.75)) < 1e-6, "Extreme bonus must clamp at -0.75")

        player.MaxFireDelay = -0.8
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay == -0.8, "Incoming MaxFireDelay below -0.75 must never be raised")
    end,

    test_dual_profile_craft_pipeline = function()
        local env = setupEnv()
        local player = env.player
        local hasRepPlus = env.Compat.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING")

        local function fillBagWithPickups(pickups)
            if hasRepPlus then
                for _, p in ipairs(pickups) do
                    T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, p.Variant, player, p)
                end
            else
                player:SetBagOfCraftingContent({})
                -- Mark pre-staged fixture pickups evaluated so the swing used to open the 1.0.12e
                -- absorber window does not transmute test pennies before removal.
                for _, p in ipairs(pickups) do
                    p:GetData().ApexTransmuted = true
                end
                fireBagUse(player, makeRng(405))
                for _, p in ipairs(pickups) do
                    T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, p)
                end
            end
        end

        if hasRepPlus then
            -- FIFO eviction: 1 rare pickup followed by 8 common pennies must evict the rare pickup.
            local blackHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, Vector(320, 280))
            T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, blackHeart.Variant, player, blackHeart)
            for _ = 1, 8 do
                local penny = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280))
                T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, penny.Variant, player, penny)
            end
            fireBagPreUse(player, makeRng(55))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
            fireBagUse(player, makeRng(55))
            local dataAfterEvict = env.SaveManager.GetRelicData(player, "t_cain")
            assert((dataAfterEvict.overclockCount or 0) == 0,
                "Rep+ FIFO 8-slot buffer must evict rare pickup after 8 common pickups")
            assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART), "Crafted item must stay intact")

            -- Partial bag (<8 slots): swinging 4 rare pickups + picking up a pedestal same frame must NOT
            -- trigger Overclock Alchemy or wipe the 4 buffered pickups.
            local partialRare = {
                T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, Vector(320, 280)),      -- weight 2
                T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_ETERNAL, Vector(320, 280)),    -- weight 2
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_LUCKYPENNY, Vector(320, 280)),    -- weight 2
                T.SpawnPickup(PickupVariant.PICKUP_BOMB, BombSubType.BOMB_GIGA, Vector(320, 280)),          -- weight 3
            }
            fillBagWithPickups(partialRare)
            fireBagPreUse(player, makeRng(302))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SPOON_BENDER, 0, true)
            fireBagUse(player, makeRng(302))

            local data = env.SaveManager.GetRelicData(player, "t_cain")
            assert((data.overclockCount or 0) == 0,
                "Partial 4-slot bag swing must NOT trigger Overclock Alchemy on same-frame pedestal pickup")

            -- Adding 4 common pickups completes the 8-slot bag (proving partial swing did not wipe the buffer).
            local fillers = {}
            for _ = 1, 4 do
                fillers[#fillers + 1] = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280))
            end
            fillBagWithPickups(fillers)

            fireBagPreUse(player, makeRng(303))
            player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)
            fireBagUse(player, makeRng(303))

            assert(data.overclockCount == 1, "Full 8-slot Rep+ craft must trigger Overclock Alchemy once")
            assert(data.totalRareWeight == 9, "Rep+ craft expected totalRareWeight=9, got " .. tostring(data.totalRareWeight))
            assert(player:HasCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS), "Crafted Polyphemus must remain intact on Rep+")
            assert(#findBonusPickups() >= 1, "High-weight Rep+ craft must spawn bonus pickup(s)")

            -- Buffer cleared after craft completion: next craft cannot reuse old rare weight.
            fireBagPreUse(player, makeRng(304))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
            fireBagUse(player, makeRng(304))
            assert(data.overclockCount == 1, "Completed craft must clear bag buffer")

            -- Delayed hold-to-craft completion (2 frames after MC_PRE_USE_ITEM) still triggers losslessly.
            local delayedRecipe = {
                T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, Vector(320, 280)),      -- weight 2
                T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_SOUL, Vector(320, 280)),       -- weight 1
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(320, 280)),
            }
            fillBagWithPickups(delayedRecipe)
            fireBagPreUse(player, makeRng(305))
            T.AdvanceFrames(2)
            player:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
            assert(data.overclockCount == 2, "Delayed hold-to-craft (2 frames) must trigger Overclock Alchemy on Rep+")
            assert(data.totalRareWeight == 12, "Expected totalRareWeight=9+3=12, got " .. tostring(data.totalRareWeight))
            assert(player:HasCollectible(CollectibleType.COLLECTIBLE_INNER_EYE), "Crafted Inner Eye must remain intact")
        else
            -- 1.0.12e Partial bag (<8 slots): must NOT trigger Overclock Alchemy on same-frame pedestal pickup.
            player:SetBagOfCraftingContent({
                BagOfCraftingPickup.BOC_SOUL_HEART,
                BagOfCraftingPickup.BOC_BLACK_HEART,
                BagOfCraftingPickup.BOC_GOLD_KEY,
                BagOfCraftingPickup.BOC_GIGA_BOMB,
            })
            fireBagPreUse(player, makeRng(403))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SPOON_BENDER, 0, true)
            fireBagUse(player, makeRng(403))
            local data = env.SaveManager.GetRelicData(player, "t_cain")
            assert((data.overclockCount or 0) == 0,
                "Partial 4-slot bag swing must NOT trigger Overclock Alchemy on 1.0.12e")

            -- 1.0.12e Path A: Full 8-slot GetBagOfCraftingContent() snapshot on MC_PRE_USE_ITEM
            player:SetBagOfCraftingContent({
                BagOfCraftingPickup.BOC_SOUL_HEART,    -- 1
                BagOfCraftingPickup.BOC_BLACK_HEART,   -- 2
                BagOfCraftingPickup.BOC_GOLD_KEY,      -- 2
                BagOfCraftingPickup.BOC_GIGA_BOMB,     -- 3
                BagOfCraftingPickup.BOC_PENNY,         -- 0
                BagOfCraftingPickup.BOC_PENNY,         -- 0
                BagOfCraftingPickup.BOC_RED_HEART,     -- 0
                BagOfCraftingPickup.BOC_BOMB,          -- 0
            })
            fireBagPreUse(player, makeRng(404))
            player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)
            fireBagUse(player, makeRng(404))

            assert(data.overclockCount == 1, "1.0.12e GetBagOfCraftingContent craft must trigger Overclock Alchemy")
            assert(data.totalRareWeight == 8, "1.0.12e Path A expected totalRareWeight=8, got " .. tostring(data.totalRareWeight))
            assert(player:HasCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS), "Crafted Polyphemus must remain intact on 1.0.12e")
            assert(#findBonusPickups() >= 1, "High-weight 1.0.12e Path A craft must spawn bonus pickup(s)")

            -- 1.0.12e Delayed hold-to-craft: if native bag stays full on frame +2, ignore unrelated pedestal;
            -- once bag empties on frame +2, apply Overclock Alchemy losslessly.
            player:SetBagOfCraftingContent({
                BagOfCraftingPickup.BOC_BLACK_HEART,   -- 2
                BagOfCraftingPickup.BOC_SOUL_HEART,    -- 1
                BagOfCraftingPickup.BOC_PENNY,
                BagOfCraftingPickup.BOC_PENNY,
                BagOfCraftingPickup.BOC_PENNY,
                BagOfCraftingPickup.BOC_PENNY,
                BagOfCraftingPickup.BOC_PENNY,
                BagOfCraftingPickup.BOC_PENNY,
            })
            fireBagPreUse(player, makeRng(4041))
            T.AdvanceFrames(2)
            player:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
            assert(data.overclockCount == 1,
                "Delayed pickup while 1.0.12e native bag is still all-8-full must NOT trigger Overclock Alchemy")
            player:SetBagOfCraftingContent({})
            player:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
            assert(data.overclockCount == 2,
                "Delayed hold-to-craft (2 frames, bag emptied) must trigger Overclock Alchemy on 1.0.12e")
            assert(data.totalRareWeight == 11, "Expected 8+3=11, got " .. tostring(data.totalRareWeight))

            -- 1.0.12e Path B: Full 8-slot fallback absorber tracker via MC_POST_ENTITY_REMOVE when GetBagOfCraftingContent is empty
            local fallbackPickups = {
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_LUCKYPENNY, Vector(340, 285)), -- 2
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_DIME, Vector(345, 280)),       -- 2
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            }
            fillBagWithPickups(fallbackPickups)
            -- Distant rare pickup must be ignored by absorber tracker.
            local farEternal = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_ETERNAL, Vector(600, 280))
            T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, farEternal)

            fireBagPreUse(player, makeRng(406))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
            fireBagUse(player, makeRng(406))

            assert(data.overclockCount == 3, "1.0.12e absorber fallback must trigger Overclock Alchemy")
            assert(data.totalRareWeight == 15, "Expected nearLucky(2)+nearDime(2)=4 added to 11 -> 15, got " .. tostring(data.totalRareWeight))
            assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART), "Crafted Sacred Heart must remain intact on 1.0.12e fallback")
        end

        -- Stale MC_PRE_USE_ITEM craft window expires past grace window (4 frames) and on MC_POST_NEW_ROOM.
        local prevCount = env.SaveManager.GetRelicData(player, "t_cain").overclockCount or 0
        local prevWeight = env.SaveManager.GetRelicData(player, "t_cain").totalRareWeight or 0
        local stalePickups = {
            T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
        }
        fillBagWithPickups(stalePickups)

        fireBagPreUse(player, makeRng(500))
        T.AdvanceFrames(4)
        if not hasRepPlus then
            player:SetBagOfCraftingContent({})
        end
        player:AddCollectible(CollectibleType.COLLECTIBLE_SPOON_BENDER, 0, true)
        assert((env.SaveManager.GetRelicData(player, "t_cain").overclockCount or 0) == prevCount,
            "Stale MC_PRE_USE_ITEM window must expire past 3-frame grace window")

        if not hasRepPlus then
            fillBagWithPickups(stalePickups)
        end
        fireBagPreUse(player, makeRng(501))
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        player:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
        assert((env.SaveManager.GetRelicData(player, "t_cain").overclockCount or 0) == prevCount,
            "MC_POST_NEW_ROOM must clear pending craft window")
        assert((env.SaveManager.GetRelicData(player, "t_cain").totalRareWeight or 0) == prevWeight,
            "Expired/room-cleared craft windows must not add rare weight")
    end,

    test_pill_and_horse_pill_gold_classification = function()
        local cases = {
            { name = "regular pill (1) -> BOC_PILL", subType = 1, expectWeight = 0 },
            { name = "blue-blue horse pill (2049) -> BOC_PILL", subType = 2049, expectWeight = 0 },
            { name = "golden pill (14) -> BOC_GOLD_PILL", subType = 14, expectWeight = 2 },
            { name = "golden horse pill (2062) -> BOC_GOLD_PILL", subType = 2062, expectWeight = 2 },
        }

        for _, spec in ipairs(cases) do
            local env = setupEnv()
            local player = env.player
            local hasRepPlus = env.Compat.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING")
            local pill = T.SpawnPickup(PickupVariant.PICKUP_PILL, spec.subType, Vector(330, 280))
            local pennies = {}
            for _ = 1, 7 do
                pennies[#pennies + 1] = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(330, 280))
            end

            if hasRepPlus then
                T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, pill.Variant, player, pill)
                for _, penny in ipairs(pennies) do
                    T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, penny.Variant, player, penny)
                end
            else
                player:SetBagOfCraftingContent({})
                for _, penny in ipairs(pennies) do
                    penny:GetData().ApexTransmuted = true
                end
                fireBagUse(player, makeRng(700))
                T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, pill)
                for _, penny in ipairs(pennies) do
                    T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, penny)
                end
            end

            fireBagPreUse(player, makeRng(701))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
            fireBagUse(player, makeRng(701))

            local data = env.SaveManager.GetRelicData(player, "t_cain")
            local gotWeight = data.totalRareWeight or 0
            local expectCount = (spec.expectWeight > 0) and 1 or 0
            assert(gotWeight == spec.expectWeight,
                spec.name .. ": expected weight=" .. tostring(spec.expectWeight) .. ", got " .. tostring(gotWeight))
            assert((data.overclockCount or 0) == expectCount,
                spec.name .. ": expected overclockCount=" .. tostring(expectCount) .. ", got " .. tostring(data.overclockCount))
        end
    end,

    test_bystander_without_relic_is_unaffected = function()
        local env = setupEnv()
        local bystander = T.CreatePlayer(PlayerType.PLAYER_CAIN_B, {
            position = Vector(200, 200),
            damage = 3.5,
            maxFireDelay = 10,
            luck = 0,
        })
        local penny = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(210, 200), { price = 0 })

        fireBagUse(bystander, makeRng(10))
        assert(penny:GetData().ApexTransmuted == nil and penny.SubType == CoinSubType.COIN_PENNY,
            "Player without Philosopher's Crucible must not transmute ground pickups")

        bystander:SetBagOfCraftingContent({ BagOfCraftingPickup.BOC_GIGA_BOMB })
        fireBagPreUse(bystander, makeRng(11))
        bystander:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
        fireBagUse(bystander, makeRng(11))

        local data = env.SaveManager.GetRelicData(bystander, "t_cain")
        assert((data.overclockCount or 0) == 0, "Bystander without Philosopher's Crucible must not trigger Overclock Alchemy")
    end,

    test_real_hold_to_craft_8_to_0_transition_without_pre_use_item = function()
        local env = setupEnv()
        local player = env.player

        -- Fill GetBagOfCraftingContent() with 8 pickups (weight = 2+2+3 = 7) and set expected craft output
        player:SetBagOfCraftingContent({
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_GIGA_BOMB,   -- 3
            BagOfCraftingPickup.BOC_PENNY,
            BagOfCraftingPickup.BOC_PENNY,
            BagOfCraftingPickup.BOC_PENNY,
            BagOfCraftingPickup.BOC_PENNY,
            BagOfCraftingPickup.BOC_PENNY,
        })
        player:SetBagOfCraftingOutput(CollectibleType.COLLECTIBLE_SACRED_HEART)

        -- Simulate 35 frames of holding Bag of Crafting WITHOUT any same-frame MC_PRE_USE_ITEM
        for _ = 1, 35 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end

        -- Picking up an unrelated pedestal while bag is STILL full (8 slots) must NOT trigger Overclock Alchemy
        player:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        local data = env.SaveManager.GetRelicData(player, "t_cain")
        assert((data.overclockCount or 0) == 0, "Unrelated pickup while bag is still 8/8 must not trigger Overclock")

        -- Bag completes craft: empties 8 -> 0 and grants Sacred Heart (no MC_PRE_USE_ITEM!)
        player:SetBagOfCraftingContent({})
        player:SetBagOfCraftingOutput(0)

        -- Mismatched itemId when prevOutput > 0 must NOT trigger or consume the snapshot
        player:AddCollectible(CollectibleType.COLLECTIBLE_INNER_EYE, 0, true)
        assert((data.overclockCount or 0) == 0, "Item not matching prevOutput must not trigger Overclock")

        -- Matching crafted output triggers lossless Overclock Alchemy
        player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
        assert(player:HasCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART), "Crafted Sacred Heart must stay intact")
        assert(data.overclockCount == 1, "Hold-to-craft 8->0 transition must trigger Overclock Alchemy once")
        assert(data.totalRareWeight == 7, "Expected full 8-slot rareWeight=7, got " .. tostring(data.totalRareWeight))

        -- Subsequent pickup must not double-trigger (snapshot cleared once consumed)
        player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)
        assert(data.overclockCount == 1, "Consumed 8->0 snapshot must not double-trigger")
    end,

    test_preexisting_bag_content_not_shadowed_and_wide_absorb_window = function()
        local env = setupEnv()
        local player = env.player
        local hasRepPlus = env.Compat.HasCallback("MC_POST_ADD_TO_BAG_OF_CRAFTING")

        -- Pre-existing 7 rare pickups already in GetBagOfCraftingContent() (e.g. before relic pickup or after Save & Continue)
        local fullContent = {
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_BLACK_HEART, -- 2
            BagOfCraftingPickup.BOC_PENNY,       -- 0 (8th slot just added)
        }
        player:SetBagOfCraftingContent(fullContent)

        -- 1 new penny added via MC_POST_ADD_TO_BAG_OF_CRAFTING (or MC_POST_ENTITY_REMOVE on 1.0.12e)
        local penny = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(330, 280))
        if hasRepPlus then
            T.FireCallback(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING, penny.Variant, player, penny)
        else
            penny:GetData().ApexTransmuted = true
            fireBagUse(player, makeRng(901))
            T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, penny)
        end

        fireBagPreUse(player, makeRng(902))
        player:AddCollectible(CollectibleType.COLLECTIBLE_POLYPHEMUS, 0, true)
        fireBagUse(player, makeRng(902))

        local data = env.SaveManager.GetRelicData(player, "t_cain")
        assert(data.overclockCount == 1, "Craft with 7 pre-existing rare + 1 new penny must trigger Overclock Alchemy")
        assert(data.totalRareWeight == 14,
            "GetBagOfCraftingContent() must take priority over partial bagBufferByPlayer (expected 14, got " .. tostring(data.totalRareWeight) .. ")")

        -- Verify widened ABSORB_WINDOW_FRAMES (16 frames) on 1.0.12e absorber fallback
        if not hasRepPlus then
            player:SetBagOfCraftingContent({})
            local delayedPickups = {
                T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, Vector(340, 280)), -- 2
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
                T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(340, 280)),
            }
            for _, p in ipairs(delayedPickups) do
                p:GetData().ApexTransmuted = true
            end
            fireBagUse(player, makeRng(903))
            T.AdvanceFrames(12)
            for _, p in ipairs(delayedPickups) do
                T.FireCallback(ModCallbacks.MC_POST_ENTITY_REMOVE, EntityType.ENTITY_PICKUP, p)
            end
            fireBagPreUse(player, makeRng(904))
            player:AddCollectible(CollectibleType.COLLECTIBLE_SACRED_HEART, 0, true)
            assert(data.overclockCount == 2 and data.totalRareWeight == 16,
                "Expected 12-frame delayed pickup absorption to succeed within widened 16-frame swing window")
        end
    end,
}
