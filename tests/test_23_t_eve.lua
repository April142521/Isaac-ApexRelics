local T = require("tests.mock_isaac")

local function loadFresh(name)
    package.loaded[name] = nil
    return require(name)
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function setupModule()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    local SaveManager = loadFresh("scripts.core.save_manager")
    local Utils = loadFresh("scripts.core.utils")
    local Brood = loadFresh("scripts.items.tainted.23_t_eve")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTEve", 1)
    SaveManager.Init(mod)
    Brood.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Brood, Registry, SaveManager, mod
end

return {
    test_clot_coagulation_armor_grows_over_survival_time_and_blocks_projectiles = function()
        local Brood, Registry = setupModule()
        local def = Registry.GetByKey("t_eve")
        local player = T.CreatePlayer(PlayerType.PLAYER_EVE_B, {
            hearts = 6,
            maxHearts = 6,
            damage = 4.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        local clot = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), player, { maxHp = 15, hp = 15 })
        assert(Brood.GetClotArmorTier(clot) == 0)

        -- 60f -> Armor Tier 1 (+5 MaxHP/HP, 12% DR)
        T.AdvanceFrames(60)
        T.TriggerFamiliarUpdate(clot)
        assert(Brood.GetClotArmorTier(clot) == 1)
        assert(approxEqual(clot.MaxHitPoints, 20.0, 1e-3) and approxEqual(clot.HitPoints, 20.0, 1e-3))

        -- 120f -> Armor Tier 2 (+10 total MaxHP, projectile ward unlocked!)
        T.AdvanceFrames(60)
        T.TriggerFamiliarUpdate(clot)
        assert(Brood.GetClotArmorTier(clot) == 2)
        assert(approxEqual(clot.MaxHitPoints, 25.0, 1e-3))

        local proj1 = T.SpawnProjectile(Vector(300, 280), Vector(-4, 0), nil)
        local colRes1 = T.TriggerFamiliarCollision(clot, proj1, false)
        assert(colRes1 == true, "Tier 2+ armored clot must return true to cleanly ignore enemy projectile without knockback")
        assert(not proj1:Exists() and proj1._dieCalls == 0, "Blocked projectile must be deleted via Remove()")

        -- Immediate second shot while ward is on cooldown passes through
        local proj2 = T.SpawnProjectile(Vector(300, 280), Vector(-4, 0), nil)
        local colRes2 = T.TriggerFamiliarCollision(clot, proj2, false)
        assert(colRes2 == nil, "Ward cooldown must prevent blocking every single frame")

        -- 300f+ -> capped at Tier 5 (60% DR)
        T.AdvanceFrames(240)
        T.TriggerFamiliarUpdate(clot)
        assert(Brood.GetClotArmorTier(clot) == 5)
        local hpBefore = clot.HitPoints
        clot:TakeDamage(10.0, 0, nil, 0)
        assert(approxEqual(clot.HitPoints, hpBefore - 4.0, 1e-3),
            "Tier 5 armor must reduce damage by 60% (10 -> 4), got delta " .. tostring(hpBefore - clot.HitPoints))
    end,

    test_sumptorium_recall_triggers_8s_crimson_overdrive_and_splitting_blood_shots_without_recursion = function()
        local _Brood, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_eve")
        local player = T.CreatePlayer(PlayerType.PLAYER_EVE_B, {
            hearts = 6,
            maxHearts = 6,
            damage = 4.0,
            maxFireDelay = 10,
        })
        player:AddCollectible(def.itemId, 0, true)

        for i = 1, 4 do
            T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(290 + i * 8, 280), player, { maxHp = 15, hp = 15 })
        end

        player:UseActiveItem(CollectibleType.COLLECTIBLE_SUMPTORIUM, 0, ActiveSlot.SLOT_POCKET)

        local rData = SaveManager.GetRelicData(player, "t_eve")
        assert(rData.pendingRoyalGuards == 3, "Expected 3 pendingRoyalGuards from 4 recalled clots, got " .. tostring(rData.pendingRoyalGuards))

        -- Overdrive grants +40% dmg and +1.0 flat TPS for 4 recalled clots
        player.Damage = 4.0
        player.MaxFireDelay = 10
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 5.6, 1e-3), "Expected +40% overdrive damage (5.6), got " .. tostring(player.Damage))
        assert(player.MaxFireDelay < 10, "Expected +1.0 flat TPS overdrive bonus")

        -- Fired tear upgrades to giant splitting blood shot
        local tear = T.SpawnTear(player.Position, Vector(10, 0), player, { damage = 5.6, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        assert(tear.Variant == TearVariant.BLOOD)
        assert(tear:HasTearFlags(TearFlags.TEAR_SPLIT))
        assert(tear.Scale > 1.4 and tear.CollisionDamage > 5.6 * 1.3)
        assert(tear:GetData().ApexOverdriveTear == true)

        -- Tear death bursts 3 airborne homing mini blood tears (ApexCrimsonSplit)
        T.FireCallback(ModCallbacks.MC_POST_TEAR_DEATH, nil, tear)
        local allTears = Isaac.FindByType(EntityType.ENTITY_TEAR)
        local splits = {}
        for _, tr in ipairs(allTears) do
            if tr:GetData().ApexCrimsonSplit == true then
                splits[#splits + 1] = tr
            end
        end
        assert(#splits == 3, "Expected 3 splitting mini blood tears, got " .. #splits)
        assert(splits[1].Height == -23.75 and splits[1]:HasTearFlags(TearFlags.TEAR_HOMING))

        -- Recursive guard: split tears do NOT trigger further overdrive upgrades or splits
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, splits[1])
        T.FireCallback(ModCallbacks.MC_POST_TEAR_DEATH, nil, splits[1])
        local splitCountAfter = 0
        for _, tr in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
            if tr:GetData().ApexCrimsonSplit == true then
                splitCountAfter = splitCountAfter + 1
            end
        end
        assert(splitCountAfter == 3, "Split tears must NEVER recursively spawn more split tears")

        -- After 240f (8s), overdrive expires
        T.AdvanceFrames(245)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.Damage = 4.0
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 4.0, 1e-3), "Overdrive must expire after 240f (8s)")
    end,

    test_royal_blood_guard_promotion_and_save_continue_persistence = function()
        local Brood, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_eve")
        local player = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { hearts = 6, maxHearts = 6, damage = 4.0 })
        player:AddCollectible(def.itemId, 0, true)

        for i = 1, 4 do
            T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(280 + i * 8, 280), player, { maxHp = 15, hp = 15 })
        end
        player:UseActiveItem(CollectibleType.COLLECTIBLE_SUMPTORIUM, 0, ActiveSlot.SLOT_POCKET)
        -- Simulate vanilla removing old clots on recall
        for _, f in ipairs(Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.BLOOD_BABY)) do
            f:Remove()
        end

        -- Re-summon 4 clots: first 3 become Royal Guards, 4th stays normal
        local c1 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), player, { maxHp = 15, hp = 15 })
        local c2 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(310, 280), player, { maxHp = 15, hp = 15 })
        local c3 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(320, 280), player, { maxHp = 15, hp = 15 })
        local c4 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(330, 280), player, { maxHp = 15, hp = 15 })

        assert(Brood.IsRoyalGuard(c1) and Brood.IsRoyalGuard(c2) and Brood.IsRoyalGuard(c3))
        assert(not Brood.IsRoyalGuard(c4), "4th clot must remain normal after 3 Royal Guard quota spent")
        assert(c1.SpriteScale.X >= 1.6 and c1.MaxHitPoints >= 37.5)
        assert(approxEqual(T.TriggerFamiliarMultiplier(c1), 2.0, 1e-4))
        assert(approxEqual(T.TriggerFamiliarMultiplier(c4), 1.0, 1e-4))

        -- Royal Guard fired tear gains TEAR_HOMING + 1.75x damage + 1.35x scale
        local rTear = T.SpawnTear(c1.Position, Vector(8, 0), c1, { damage = 4.0, scale = 1.0 })
        T.TriggerFamiliarFireProjectile(rTear, c1)
        assert(rTear:HasTearFlags(TearFlags.TEAR_HOMING))
        assert(approxEqual(rTear.CollisionDamage, 7.0, 1e-3))
        assert(approxEqual(rTear.Scale, 1.35, 1e-3))

        -- Save & Continue restores Royal Guard status on surviving clots
        local rData = SaveManager.GetRelicData(player, "t_eve")
        assert(rData.savedRoyalCount == 3)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        -- Simulate fresh entity handles after Continue (new clots with fresh ptrHash/InitSeed)
        for _, f in ipairs(Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.BLOOD_BABY)) do
            f:Remove()
        end
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local restored1 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), player, { maxHp = 15, hp = 15 })
        local restored2 = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(310, 280), player, { maxHp = 15, hp = 15 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Brood.IsRoyalGuard(restored1) and Brood.IsRoyalGuard(restored2),
            "Royal Guard status must re-apply on surviving clots after Save & Continue")
    end,

    test_zero_clot_sumptorium_noop_and_non_holder_isolation = function()
        local Brood, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_eve")
        local holder = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { controllerIndex = 0, damage = 4.0 })
        holder:AddCollectible(def.itemId, 0, true)

        -- Using Sumptorium with 0 clots does not trigger Overdrive
        holder:UseActiveItem(CollectibleType.COLLECTIBLE_SUMPTORIUM, 0, ActiveSlot.SLOT_POCKET)
        holder.Damage = 4.0
        holder:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        holder:EvaluateItems()
        assert(approxEqual(holder.Damage, 4.0, 1e-4), "0-clot Sumptorium must not grant Overdrive")

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { controllerIndex = 1, damage = 4.0 })
        local nClot = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), nonHolder, { maxHp = 15, hp = 15 })
        T.AdvanceFrames(120)
        T.TriggerFamiliarUpdate(nClot)
        assert(Brood.GetClotArmorTier(nClot) == 0 and nClot.MaxHitPoints == 15)
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_eve == nil)
    end,

    test_1_0_12e_multiplier_arg1_number_safety_async_recall_and_continue_quota_guard = function()
        local Brood, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_eve")
        local player = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { hearts = 6, maxHearts = 6, damage = 4.0 })
        player:AddCollectible(def.itemId, 0, true)

        -- (1) REPENTOGON 1.0.12e main_ex.lua:1433 RunAdditiveFirstArgCallback can pass a number as arg 1 -> MUST NOT crash!
        local okCall, res = pcall(T.FireCallback, ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, FamiliarVariant.BLOOD_BABY, 1.35, 1.0, player)
        assert(okCall == true, "MC_EVALUATE_FAMILIAR_MULTIPLIER must not crash when arg 1 is a number on 1.0.12e: " .. tostring(res))

        -- (2) Async Sumptorium recall: old Royal Guards removed AFTER a new Royal Guard spawns must NOT decrement new savedRoyalCount!
        local rData = SaveManager.GetRelicData(player, "t_eve")
        rData.pendingRoyalGuards = 2
        local oldRoyal = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(290, 280), player, { maxHp = 15, hp = 15 })
        assert(Brood.IsRoyalGuard(oldRoyal) and rData.savedRoyalCount == 1)

        player:UseActiveItem(CollectibleType.COLLECTIBLE_SUMPTORIUM, 0, ActiveSlot.SLOT_POCKET)
        -- New Royal Guard spawns BEFORE old recalled Royal Guard finishes flying back & removing!
        local newRoyal = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(310, 280), player, { maxHp = 15, hp = 15 })
        assert(Brood.IsRoyalGuard(newRoyal) and rData.savedRoyalCount == 1)
        oldRoyal:Remove() -- async recall completion
        assert(rData.savedRoyalCount == 1,
            "Async removal of recalled old Royal Guard must NOT decrement newly spawned savedRoyalCount, got " .. tostring(rData.savedRoyalCount))

        -- (3) Save & Continue: MC_FAMILIAR_UPDATE firing before MC_POST_PEFFECT_UPDATE must NOT consume pendingRoyalGuards on surviving normal clots!
        rData.pendingRoyalGuards = 2
        rData.savedRoyalCount = 0
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local survivingNormal = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), player, { maxHp = 15, hp = 15 })
        T.TriggerFamiliarUpdate(survivingNormal)
        assert(SaveManager.GetRelicData(player, "t_eve").pendingRoyalGuards == 2,
            "Surviving clots updated on Continue frame 1 must NOT consume pendingRoyalGuards quota")
    end,

    test_coop_continue_keeps_p2_quota_guarded_until_p2_restores = function()
        local Brood, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_eve")
        local p1 = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_EVE_B, { controllerIndex = 1, hearts = 6, maxHearts = 6 })
        p1:AddCollectible(def.itemId, 0, true)
        p2:AddCollectible(def.itemId, 0, true)

        SaveManager.GetRelicData(p2, "t_eve").pendingRoyalGuards = 2
        SaveManager.GetRelicData(p2, "t_eve").savedRoyalCount = 0

        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        -- P1 runs its first peffect tick BEFORE P2's surviving clot initializes on Continue
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p1)
        local p2SurvivingClot = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(340, 280), p2, { maxHp = 15, hp = 15 })
        assert(not Brood.IsRoyalGuard(p2SurvivingClot) and SaveManager.GetRelicData(p2, "t_eve").pendingRoyalGuards == 2,
            "P1 Continue tick must NOT unlock P2's pendingRoyalGuards before P2 restores")
    end,
}
