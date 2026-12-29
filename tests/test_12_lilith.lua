local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupLilith(savedJson)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("LilithRelicTest", 1)
    if savedJson ~= nil then
        mod:SaveData(savedJson)
    end
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local PrimevalWomb = loadFresh("scripts.items.normal.12_lilith")
    PrimevalWomb.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, PrimevalWomb
end

return {
    test_box_of_friends_echo_persists_strictly_one_room_and_survives_continue = function()
        local mod, _, Registry, SaveManager = setupLilith(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH, {
            controllerIndex = 0,
            activeItems = { [ActiveSlot.SLOT_PRIMARY] = CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS },
        })
        local def = Registry.GetByKey("lilith")
        lilith:AddCollectible(def.itemId, 0, true)

        -- Room A: use Box of Friends twice (stacks pendingEchoStacks = 2, capped at 4)
        lilith:UseActiveItem(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 0, ActiveSlot.SLOT_PRIMARY)
        lilith:UseActiveItem(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 0, ActiveSlot.SLOT_PRIMARY)
        local rData = SaveManager.GetRelicData(lilith, "lilith")
        assert(rData.pendingEchoStacks == 2, "Expected pendingEchoStacks == 2, got " .. tostring(rData.pendingEchoStacks))
        assert(rData.activeEchoStacks == 0)

        -- Cap check at 4
        for _ = 1, 5 do
            lilith:UseActiveItem(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 0, ActiveSlot.SLOT_PRIMARY)
        end
        assert(rData.pendingEchoStacks == 4, "Expected pendingEchoStacks capped at 4")

        -- Enter Room B: promotes pending -> active, applies Box of Friends echo, and triggers CACHE_FAMILIARS
        local familiarCacheCount = 0
        mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, p, flag)
            if p == lilith and flag == CacheFlag.CACHE_FAMILIARS then
                familiarCacheCount = familiarCacheCount + 1
            end
        end)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(rData.pendingEchoStacks == 0)
        assert(rData.activeEchoStacks == 4)
        assert(lilith:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS) == 4,
            "Expected 4 Box of Friends echo effects applied in Room B")
        assert(familiarCacheCount >= 1, "Echo promotion must evaluate CACHE_FAMILIARS so duplicated familiars spawn immediately")

        -- Save & Continue mid-Room B preserves activeEchoStacks and invalidates cached familiar multipliers
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = Isaac.LoadModData(mod)
        local _, _, Reg2, Save2 = setupLilith(savedJson)
        local restored = T.CreatePlayer(PlayerType.PLAYER_LILITH, { controllerIndex = 0 })
        local restoredFam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 260), restored)
        restoredFam._cachedMultiplier = 1.0 -- stale pre-continue cached value
        restored:AddCollectible(Reg2.GetByKey("lilith").itemId, 0, false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        local rData2 = Save2.GetRelicData(restored, "lilith")
        assert(rData2.activeEchoStacks == 4, "activeEchoStacks must survive Save & Continue")
        assert(restored:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS) == 4,
            "Room B echo effect must be restored after Save & Continue")
        assert(approxEqual(restoredFam:GetMultiplier(), 1.35),
            "Continue reconcile must invalidate cached familiar multipliers so 1.35x applies immediately")

        -- Enter Room C without reusing Box of Friends: echo expires (no infinite chaining)
        restored:GetEffects():RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 4)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(rData2.activeEchoStacks == 0, "Echo must expire in Room C")
        assert(restored:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS) == 0,
            "Echo must NOT carry over into Room C")

        -- Warm Exit-to-Menu -> Continue in Room A with pendingEchoStacks > 0 must NOT prematurely fire echo during pre-start MC_POST_NEW_ROOM
        restored:UseActiveItem(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 0, ActiveSlot.SLOT_PRIMARY)
        assert(rData2.pendingEchoStacks == 1)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)
        assert(restored:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS) == 0,
            "Warm Continue pre-start MC_POST_NEW_ROOM must NOT grant free Box of Friends echo in the same room")
        assert(Save2.GetRelicData(restored, "lilith").pendingEchoStacks == 1,
            "Warm Continue must preserve pendingEchoStacks == 1 until actually entering a new room")
    end,

    test_familiar_multiplier_applies_1_35x_for_holders_only = function()
        local _, _, Registry = setupLilith(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH, { controllerIndex = 0 })
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        local def = Registry.GetByKey("lilith")

        local lilithFam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 260), lilith)
        local isaacFam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(340, 260), isaac)
        assert(approxEqual(lilithFam:GetMultiplier(), 1.0))

        -- Acquiring Primeval Womb invalidates cached multiplier and applies 1.35x only for holder
        lilith:AddCollectible(def.itemId, 0, true)
        assert(approxEqual(lilithFam:GetMultiplier(), 1.35),
            "Expected holder familiar multiplier 1.35, got " .. tostring(lilithFam:GetMultiplier()))
        assert(approxEqual(T.TriggerFamiliarMultiplier(lilithFam, 2.0), 2.7),
            "Expected stacked BFFs multiplier 2.0 * 1.35 = 2.7")
        assert(approxEqual(isaacFam:GetMultiplier(), 1.0),
            "Non-holder familiar multiplier must stay 1.0")
    end,

    test_familiar_projectiles_inherit_holder_tear_flags = function()
        local _, _, Registry = setupLilith(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH, { controllerIndex = 0 })
        lilith.TearFlags = TearFlags.TEAR_HOMING | TearFlags.TEAR_POISON
        lilith:AddCollectible(Registry.GetByKey("lilith").itemId, 0, true)

        local incubus = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 260), lilith)
        local twisted = T.SpawnFamiliar(FamiliarVariant.TWISTED_BABY, 0, Vector(310, 260), lilith)
        local generic = T.SpawnFamiliar(FamiliarVariant.SUCCUBUS, 0, Vector(320, 260), lilith)

        local t1 = T.SpawnTear(incubus.Position, Vector(10, 0), incubus)
        T.TriggerFamiliarFireProjectile(t1, incubus)
        assert(t1:HasTearFlags(TearFlags.TEAR_HOMING) and t1:HasTearFlags(TearFlags.TEAR_POISON),
            "Incubus tear must inherit holder's TearFlags")

        local t2 = T.SpawnTear(twisted.Position, Vector(10, 0), twisted)
        T.TriggerFamiliarFireProjectile(t2, twisted)
        assert(t2:HasTearFlags(TearFlags.TEAR_HOMING) and t2:HasTearFlags(TearFlags.TEAR_POISON),
            "Twisted Baby tear must inherit holder's TearFlags")

        -- Fallback via MC_POST_TEAR_INIT also works if familiar spawns tear directly
        local t3 = T.SpawnTear(generic.Position, Vector(10, 0), generic)
        T.FireCallback(ModCallbacks.MC_POST_TEAR_INIT, nil, t3)
        assert(t3:HasTearFlags(TearFlags.TEAR_HOMING) and t3:HasTearFlags(TearFlags.TEAR_POISON),
            "Generic familiar tear must inherit holder's TearFlags via MC_POST_TEAR_INIT fallback")

        -- Non-holder familiar tear is unaffected
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
        isaac.TearFlags = TearFlags.TEAR_HOMING
        local isaacFam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(200, 200), isaac)
        local t4 = T.SpawnTear(isaacFam.Position, Vector(10, 0), isaacFam)
        T.TriggerFamiliarFireProjectile(t4, isaacFam)
        assert(not t4:HasTearFlags(TearFlags.TEAR_HOMING), "Non-holder familiar tear must not inherit flags")
    end,

    test_bonus_charge_chance_scales_per_three_familiars_and_charges_primary_active = function()
        local _, _, Registry, _, _, PrimevalWomb = setupLilith(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(0), 0.0))
        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(2), 0.0))
        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(3), 0.12))
        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(6), 0.24))
        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(15), 0.60))
        assert(approxEqual(PrimevalWomb.GetBonusChargeChance(30), 0.60))

        T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, {
            Name = "Box of Friends",
            Type = ItemType.ITEM_ACTIVE,
            MaxCharges = 4,
        })
        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH, {
            controllerIndex = 0,
            activeItems = { [ActiveSlot.SLOT_PRIMARY] = CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS },
            activeCharges = { [ActiveSlot.SLOT_PRIMARY] = 1 },
        })
        local def = Registry.GetByKey("lilith")
        lilith:AddCollectible(def.itemId, 0, true)

        -- Force deterministic low RNG roll (< 0.12)
        lilith._itemRngs[def.itemId] = {
            RandomFloat = function() return 0.05 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
        }

        -- Only 2 familiars -> 0% chance, no charge granted
        T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 260), lilith)
        T.SpawnFamiliar(FamiliarVariant.TWISTED_BABY, 0, Vector(310, 260), lilith)
        local foe1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 10)
        foe1:Kill()
        assert(lilith:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 1, "2 familiars must not grant bonus charge")

        -- 3rd familiar -> 12% chance (> 0.05 roll), grants +1 charge
        T.SpawnFamiliar(FamiliarVariant.SUCCUBUS, 0, Vector(320, 260), lilith)
        local foe2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 10)
        foe2:Kill()
        assert(lilith:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 2,
            "Expected +1 charge with 3 familiars, got " .. tostring(lilith:GetActiveCharge(ActiveSlot.SLOT_PRIMARY)))

        -- Full active charge must not overcharge past MaxCharges
        lilith:SetActiveCharge(4, ActiveSlot.SLOT_PRIMARY)
        local foe3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(430, 260), 10)
        foe3:Kill()
        assert(lilith:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) == 4, "Must not overcharge when NeedsCharge is false")
    end,
}
