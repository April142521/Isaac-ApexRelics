local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupApollyon(savedJson)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SACRED_HEART, { Name = "Sacred Heart", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SAD_ONION, { Name = "Sad Onion", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_BREAKFAST, { Name = "Breakfast", Type = ItemType.ITEM_PASSIVE, Quality = 0 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_R_KEY, { Name = "R Key", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_VOID, { Name = "Void", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_D100, { Name = "D100", Type = ItemType.ITEM_ACTIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_PLAN_C, { Name = "Plan C", Type = ItemType.ITEM_ACTIVE, Quality = 0 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_GENESIS, { Name = "Genesis", Type = ItemType.ITEM_ACTIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_DAMOCLES, { Name = "Damocles", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_GLOWING_HOUR_GLASS, { Name = "Glowing Hourglass", Type = ItemType.ITEM_ACTIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_ABYSS, { Name = "Abyss", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_D4, { Name = "D4", Type = ItemType.ITEM_ACTIVE, Quality = 2 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_METRONOME, { Name = "Metronome", Type = ItemType.ITEM_ACTIVE, Quality = 1 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_TAMMYS_HEAD, { Name = "Tammy's Head", Type = ItemType.ITEM_ACTIVE, Quality = 2 })

    local mod = RegisterMod("ApollyonRelicTest", 1)
    if savedJson ~= nil then
        mod:SaveData(savedJson)
    end
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local SingularityCore = loadFresh("scripts.items.normal.14_apollyon")
    SingularityCore.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, SingularityCore
end

return {
    test_void_passive_refines_by_quality_skips_capped_speed_and_ignores_black_rune = function()
        local _, _, Registry, SaveManager, _, SingularityCore = setupApollyon(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(approxEqual(SingularityCore.GetQualityRefinementBudget(0), 1.0))
        assert(approxEqual(SingularityCore.GetQualityRefinementBudget(1), 1.5))
        assert(approxEqual(SingularityCore.GetQualityRefinementBudget(2), 2.0))
        assert(approxEqual(SingularityCore.GetQualityRefinementBudget(3), 3.0))
        assert(approxEqual(SingularityCore.GetQualityRefinementBudget(4), 4.0))

        local apollyon = T.CreatePlayer(PlayerType.PLAYER_APOLLYON, {
            controllerIndex = 0,
            damage = 3.5,
            maxFireDelay = 10.0,
            moveSpeed = 1.90, -- >= 1.85 -> speed MUST receive 0 budget!
            tearRange = 260.0,
            shotSpeed = 1.0,
            luck = 0.0,
        })
        apollyon:AddCollectible(Registry.GetByKey("apollyon").itemId, 0, true)

        -- Black Rune must be completely ignored
        local brPed = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, Vector(300, 260), { seed = 4101 })
        T.TriggerPickupVoided(brPed, true)
        local rData = SaveManager.GetRelicData(apollyon, "apollyon")
        assert((rData.voidCount or 0) == 0, "Black Rune must be ignored by MC_PRE_PICKUP_VOIDED")

        -- Real Void on Q4 passive allocates 4.0 budget with ZERO speed waste
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_VOID, CollectibleType.COLLECTIBLE_VOID, apollyon:GetDropRNG(), apollyon)
        local q4Ped = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SACRED_HEART, Vector(320, 260), { seed = 4102 })
        T.TriggerPickupVoided(q4Ped, false)

        assert(rData.voidCount == 1)
        assert(approxEqual(rData.refinedStats.speed, 0.0),
            "Capped MoveSpeed (>= 1.85) must receive ZERO speed budget, got " .. tostring(rData.refinedStats.speed))
        assert(rData.refinedStats.damage > 0 and rData.refinedStats.tps > 0 and rData.refinedStats.range > 0 and rData.refinedStats.luck > 0,
            "Expected all other stats refined from Q4 budget")
        assert(apollyon.Damage > 3.5 and apollyon.MaxFireDelay < 10.0 and apollyon.TearRange > 260.0)

        -- Local Co-op non-holder casting Void must NOT credit P1 holder
        local coopP2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_VOID, CollectibleType.COLLECTIBLE_VOID, coopP2:GetDropRNG(), coopP2)
        local coopPed = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(340, 260), { seed = 4103 })
        T.TriggerPickupVoided(coopPed, false)
        assert(rData.voidCount == 1, "Non-holder Co-op P2 Void must NOT credit P1 holder, got voidCount=" .. tostring(rData.voidCount))
    end,

    test_orbiting_satellites_pull_enemies_crush_bullets_and_deal_contact_damage = function()
        local _, _, Registry, SaveManager, _, SingularityCore = setupApollyon(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(SingularityCore.GetSatelliteCount(0) == 0)
        assert(SingularityCore.GetSatelliteCount(1) == 0)
        assert(SingularityCore.GetSatelliteCount(2) == 1)
        assert(SingularityCore.GetSatelliteCount(12) == 6)
        assert(SingularityCore.GetSatelliteCount(20) == 6)

        local apollyon = T.CreatePlayer(PlayerType.PLAYER_APOLLYON, {
            controllerIndex = 0,
            position = Vector(320, 280),
            damage = 5.0,
        })
        apollyon:AddCollectible(Registry.GetByKey("apollyon").itemId, 0, true)

        -- Void 2 passives -> 1 satellite orbiting at radius 62
        local p1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(280, 260), { seed = 4201 })
        local p2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BREAKFAST, Vector(300, 260), { seed = 4202 })
        T.TriggerPickupVoided(p1, false)
        T.TriggerPickupVoided(p2, false)
        assert(SaveManager.GetRelicData(apollyon, "apollyon").voidCount == 2)

        -- At frame 0, angle = 0 -> satellite position = player.Position + (62, 0) = (382, 280)
        local satPos = Vector(382, 280)
        local nearFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(388, 280), 50)
        local pullFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 280), 50)
        local proj = T.SpawnProjectile(Vector(395, 280), Vector(-2, 0), nearFoe)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, apollyon)

        assert(not proj:Exists() and proj._dieCalls == 0, "Satellite must crush projectile via Remove(), not Die()")
        assert(nearFoe.HitPoints < 50, "Satellite must deal contact damage to enemy within radius 26")
        assert(pullFoe.Velocity.X < 0, "Satellite gravity must pull nearby enemy inward, got vel.X=" .. tostring(pullFoe.Velocity.X))
    end,

    test_unsafe_actives_never_raw_cast_and_fallback_to_gravity_nova_pulse = function()
        local mod, _, Registry, SaveManager, _, SingularityCore = setupApollyon(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local unsafeActives = {
            CollectibleType.COLLECTIBLE_PLAN_C,
            CollectibleType.COLLECTIBLE_R_KEY,
            CollectibleType.COLLECTIBLE_GENESIS,
            CollectibleType.COLLECTIBLE_GLOWING_HOUR_GLASS,
            CollectibleType.COLLECTIBLE_DAMOCLES,
            CollectibleType.COLLECTIBLE_VOID,
            CollectibleType.COLLECTIBLE_ABYSS,
            CollectibleType.COLLECTIBLE_D4,
            CollectibleType.COLLECTIBLE_D100,
            CollectibleType.COLLECTIBLE_METRONOME,
        }
        for _, id in ipairs(unsafeActives) do
            assert(SingularityCore.IsSafeMiniPulseActive(id) == false,
                "Unsafe active " .. tostring(id) .. " must be rejected by IsSafeMiniPulseActive")
        end
        assert(SingularityCore.IsSafeMiniPulseActive(CollectibleType.COLLECTIBLE_TAMMYS_HEAD) == true)

        local useItemCalls = 0
        mod:AddCallback(ModCallbacks.MC_USE_ITEM, function()
            useItemCalls = useItemCalls + 1
        end)

        local apollyon = T.CreatePlayer(PlayerType.PLAYER_APOLLYON, {
            controllerIndex = 0,
            position = Vector(320, 280),
            damage = 6.0,
        })
        apollyon:AddCollectible(Registry.GetByKey("apollyon").itemId, 0, true)

        -- Absorb R Key + D100 -> 2 voids = 1 satellite, absorbedActives has both
        local rKeyPed = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_R_KEY, Vector(280, 260), { seed = 4301 })
        local d100Ped = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_D100, Vector(300, 260), { seed = 4302 })
        T.TriggerPickupVoided(rKeyPed, false)
        T.TriggerPickupVoided(d100Ped, false)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(430, 280), 100)
        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)

        -- Advance to frame 180 to trigger periodic miniature pulse
        T.AdvanceFrames(180)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, apollyon)

        assert(useItemCalls == 0, "Satellites must NEVER raw-cast UseActiveItem on absorbed unsafe actives")
        assert(foe.HitPoints < 100, "Gravity Nova fallback pulse must damage nearby enemy")
        local tearsAfter = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#tearsAfter > tearsBefore, "Gravity Nova fallback must emit an airborne TEAR_RIFT shard")
        local shard = tearsAfter[#tearsAfter]
        assert(shard.Height == -23.75, "Spawned shard must have Height == -23.75")
        assert(shard:HasTearFlags(TearFlags.TEAR_RIFT), "Spawned shard must have TEAR_RIFT")

        -- Save & Continue preserves voidCount, refinedStats, and absorbedActives
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = Isaac.LoadModData(mod)
        local _, _, Reg2, Save2 = setupApollyon(savedJson)
        local restored = T.CreatePlayer(PlayerType.PLAYER_APOLLYON, { controllerIndex = 0 })
        restored:AddCollectible(Reg2.GetByKey("apollyon").itemId, 0, false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local rData2 = Save2.GetRelicData(restored, "apollyon")
        assert(rData2.voidCount == 2, "Apollyon voidCount must persist across Save & Continue")
        assert(#rData2.absorbedActives == 2, "Apollyon absorbedActives must persist across Save & Continue")
        -- Curated Crack the Sky pulse must NOT double-stack CRACK_THE_SKY vanilla damage + TakeDamage
        local cMod, _, cReg = setupApollyon(nil)
        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_CRACK_THE_SKY, { Name = "Crack the Sky", Type = ItemType.ITEM_ACTIVE, Quality = 1 })
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local cAp = T.CreatePlayer(PlayerType.PLAYER_APOLLYON, { controllerIndex = 0, position = Vector(320, 280), damage = 5.0 })
        cAp:AddCollectible(cReg.GetByKey("apollyon").itemId, 0, true)
        local cp1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_CRACK_THE_SKY, Vector(280, 260), { seed = 4401 })
        local cp2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BREAKFAST, Vector(300, 260), { seed = 4402 })
        T.TriggerPickupVoided(cp1, false)
        T.TriggerPickupVoided(cp2, false)
        local cFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(430, 280), 100)
        T.AdvanceFrames(180)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, cAp)
        assert(#Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.CRACK_THE_SKY) == 0,
            "Crack the Sky mini-pulse must not double-stack damaging CRACK_THE_SKY effect with TakeDamage")
        assert(cFoe.HitPoints < 100 and cMod ~= nil)
    end,
}
