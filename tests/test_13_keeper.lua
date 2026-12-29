local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupKeeper(savedJson)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("KeeperRelicTest", 1)
    if savedJson ~= nil then
        mod:SaveData(savedJson)
    end
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local MidasVault = loadFresh("scripts.items.normal.13_keeper")
    MidasVault.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, MidasVault
end

return {
    test_deep_pockets_expands_cap_to_999_and_restores_once_after_continue = function()
        local mod, Compat, Registry = setupKeeper(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER, {
            controllerIndex = 0,
            hearts = 6,
            maxHearts = 6,
            coins = 20,
        })
        assert(keeper:GetMaxCoins() == 99)

        local def = Registry.GetByKey("keeper")
        keeper:AddCollectible(def.itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, keeper)
        assert(Compat.GetInnateCollectibleCount(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_keeper") == 1)
        assert(keeper:GetMaxCoins() == 999)
        keeper:AddCoins(300)
        assert(keeper:GetNumCoins() == 320)

        -- Save & Continue clears innate Deep Pockets and Midas Vault must restore strictly once (count == 1)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = Isaac.LoadModData(mod)

        local _, Compat2, Reg2 = setupKeeper(savedJson)
        local restored = T.CreatePlayer(PlayerType.PLAYER_KEEPER, {
            controllerIndex = 0,
            hearts = 6,
            maxHearts = 6,
            coins = 320,
        })
        restored:AddCollectible(Reg2.GetByKey("keeper").itemId, 0, false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(Compat2.GetInnateCollectibleCount(restored, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_keeper") == 0)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        assert(Compat2.GetInnateCollectibleCount(restored, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_keeper") == 1,
            "Deep Pockets innate count must be strictly 1 after continue")
        assert(restored:GetMaxCoins() == 999)

        -- Glowing Hourglass rewind losing Midas Vault must revoke innate Deep Pockets immediately
        restored:RemoveCollectible(Reg2.GetByKey("keeper").itemId)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        assert(Compat2.GetInnateCollectibleCount(restored, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_keeper") == 0,
            "Hourglass/loss of Midas Vault must revoke innate Deep Pockets")
        assert(restored:GetMaxCoins() == 99)
    end,

    test_coin_count_scales_damage_multiplier_and_flat_tps_per_ten_coins = function()
        local _, _, Registry, _, Utils, MidasVault = setupKeeper(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(approxEqual(MidasVault.GetCoinDamageMult(0), 1.0))
        assert(approxEqual(MidasVault.GetCoinDamageMult(50), 1.15))
        assert(approxEqual(MidasVault.GetCoinDamageMult(200), 1.60))
        assert(approxEqual(MidasVault.GetCoinDamageMult(999), 3.0))

        assert(approxEqual(MidasVault.GetCoinFlatTps(0), 0.0))
        assert(approxEqual(MidasVault.GetCoinFlatTps(50), 0.40))
        assert(approxEqual(MidasVault.GetCoinFlatTps(200), 1.60))
        assert(approxEqual(MidasVault.GetCoinFlatTps(999), 4.0))

        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER, {
            controllerIndex = 0,
            damage = 4.0,
            maxFireDelay = 10.0,
            coins = 0,
        })
        keeper:AddCollectible(Registry.GetByKey("keeper").itemId, 0, true)

        local checkpoints = { 0, 50, 200, 999 }
        for _, coins in ipairs(checkpoints) do
            keeper._coins = coins
            keeper.Damage = 4.0
            keeper.MaxFireDelay = 10.0
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, keeper)
            if coins == 0 then
                keeper:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
                keeper:EvaluateItems()
            end
            local expectedDmg = 4.0 * MidasVault.GetCoinDamageMult(coins)
            local ref = { MaxFireDelay = 10.0 }
            Utils.AddFlatTears(ref, MidasVault.GetCoinFlatTps(coins))
            assert(approxEqual(keeper.Damage, expectedDmg, 1e-3),
                "Coins=" .. coins .. ": expected dmg " .. expectedDmg .. ", got " .. tostring(keeper.Damage))
            assert(approxEqual(keeper.MaxFireDelay, ref.MaxFireDelay, 1e-3),
                "Coins=" .. coins .. ": expected MaxFireDelay " .. ref.MaxFireDelay .. ", got " .. tostring(keeper.MaxFireDelay))
        end
    end,

    test_gold_magazine_loads_only_at_full_hp_and_caps_at_60 = function()
        local _, _, Registry, SaveManager, _, MidasVault = setupKeeper(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_PENNY) == 3)
        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_DOUBLEPACK) == 6)
        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_NICKEL) == 8)
        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_DIME) == 15)
        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_LUCKYPENNY) == 6)
        assert(MidasVault.GetAmmoForCoinSubType(CoinSubType.COIN_GOLDEN) == 10)

        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER, {
            controllerIndex = 0,
            hearts = 4,
            maxHearts = 6,
            coins = 10,
        })
        keeper:AddCollectible(Registry.GetByKey("keeper").itemId, 0, true)

        -- Injured Keeper touching a coin (even if healed between PRE and POST) must NOT load goldMag
        local cInjured = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(300, 280), { seed = 3101 })
        T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, PickupVariant.PICKUP_COIN, cInjured, keeper, false)
        keeper._hearts = 6 -- healed by coin pickup
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_COLLISION, PickupVariant.PICKUP_COIN, cInjured, keeper, false)
        local rData = SaveManager.GetRelicData(keeper, "keeper")
        assert((rData.goldMag or 0) == 0, "Injured Keeper must not load goldMag, got " .. tostring(rData.goldMag))

        -- Full HP Keeper touching a penny loads +3 once (PRE + POST deduped)
        local cFull = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(310, 280), { seed = 3102 })
        T.TriggerPickupCollision(cFull, keeper, false)
        assert(rData.goldMag == 3, "Expected goldMag == 3 after full-HP penny, got " .. tostring(rData.goldMag))

        -- Dime adds +15 -> 18, and cap stays at 60
        for i = 1, 5 do
            local dime = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_DIME, Vector(320 + i, 280), { seed = 3200 + i })
            T.TriggerPickupCollision(dime, keeper, false)
        end
        assert(rData.goldMag == 60, "Expected goldMag capped at 60, got " .. tostring(rData.goldMag))
    end,

    test_triple_shot_same_frame_consumes_one_volley_spawns_flies_and_bursts_coins_on_kill = function()
        local _, _, Registry, SaveManager = setupKeeper(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER, {
            controllerIndex = 0,
            hearts = 6,
            maxHearts = 6,
            damage = 5.0,
        })
        keeper:AddCollectible(Registry.GetByKey("keeper").itemId, 0, true)
        local rData = SaveManager.GetRelicData(keeper, "keeper")
        rData.goldMag = 5

        -- Fire 3 tears on the same frame -> only 1 goldMag consumed, all 3 upgraded
        T.AdvanceFrames(1)
        local tears = {}
        for i = 1, 3 do
            local t = T.SpawnTear(keeper.Position, Vector(10, (i - 2) * 2), keeper, { damage = 5.0 })
            T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t)
            tears[i] = t
        end
        assert(rData.goldMag == 4, "Triple-shot in same frame must spend exactly 1 goldMag, got " .. tostring(rData.goldMag))
        for i = 1, 3 do
            assert(tears[i].Variant == TearVariant.COIN, "Gold round must become TearVariant.COIN")
            assert(tears[i]:HasTearFlags(TearFlags.TEAR_PIERCING), "Gold round must gain TEAR_PIERCING")
            assert(tears[i]:HasTearFlags(TearFlags.TEAR_MIDAS), "Gold round must gain TEAR_MIDAS")
            assert(approxEqual(tears[i].CollisionDamage, 5.0 * 1.35), "Gold round must gain 1.35x damage")
            assert(tears[i]:GetData().ApexGoldRound == true)
        end

        -- Cancelled hit on enemy must NOT spawn blue flies or stamp goldMarkedKill
        local modRef = RegisterMod("CancelHitGuard", 1)
        local cancelNext = true
        modRef:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.EARLY, function()
            if cancelNext then return false end
        end)
        local shieldedFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(440, 280), 40)
        shieldedFoe:TakeDamage(tears[1].CollisionDamage, 0, { Entity = tears[1] }, 0)
        assert(keeper:GetNumBlueFlies() == 0, "Cancelled Gold Round hit must NOT spawn blue flies")
        cancelNext = false

        -- Real hit spawns 1 blue fly (rate-limited for 12 frames per enemy)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 40)
        foe:TakeDamage(tears[1].CollisionDamage, 0, { Entity = tears[1] }, 0)
        assert(keeper:GetNumBlueFlies() == 1, "Expected 1 blue fly spawned on Gold Round hit")
        foe:TakeDamage(tears[2].CollisionDamage, 0, { Entity = tears[2] }, 0)
        assert(keeper:GetNumBlueFlies() == 1, "Blue fly spawn must respect 12-frame cooldown per enemy")

        T.AdvanceFrames(12)
        foe:TakeDamage(tears[3].CollisionDamage, 0, { Entity = tears[3] }, 0)
        assert(keeper:GetNumBlueFlies() == 2, "Expected 2nd blue fly after 12-frame cooldown")

        -- Kill while gold-marked bursts 2-4 coins
        local coinsBefore = #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN)
        foe:Kill()
        local coinsAfter = #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN)
        local burst = coinsAfter - coinsBefore
        assert(burst >= 2 and burst <= 4, "Expected 2-4 coins burst on Gold Round kill, got " .. tostring(burst))
    end,
}
