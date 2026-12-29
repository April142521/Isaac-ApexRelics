local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.27_t_eden"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local GlitchKernel = require("scripts.items.tainted.27_t_eden")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTEden", 1)
    SaveManager.Init(mod)
    GlitchKernel.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, GlitchKernel
end

local function registerTestItems()
    -- Standard passives across qualities 0..4
    T.RegisterCollectibleConfig(101, { Name = "LowQ0", Quality = 0, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(102, { Name = "LowQ1", Quality = 1, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(103, { Name = "MidQ2", Quality = 2, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(104, { Name = "HighQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(105, { Name = "TopQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(106, { Name = "AngelQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(107, { Name = "DevilQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(108, { Name = "QuestHidden", Quality = 4, Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    T.RegisterCollectibleConfig(109, { Name = "NoEdenQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_NO_EDEN })
    T.RegisterCollectibleConfig(110, { Name = "HiddenQ4", Quality = 4, Type = ItemType.ITEM_PASSIVE, Hidden = true })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_BREAKFAST, { Name = "Breakfast", Quality = 1, Type = ItemType.ITEM_PASSIVE })
end

return {
    test_non_holder_ignored_and_no_save_bloat = function()
        local _, _, _, SaveManager = setup()
        registerTestItems()

        local p = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { hearts = 6, maxHearts = 6 })
        p:AddCollectible(102, 0, true, ItemPoolType.POOL_TREASURE)
        T.SetPoolItems(ItemPoolType.POOL_TREASURE, { 101, 102, 103, 104 })

        local proj = T.SpawnProjectile(Vector(350, 280), Vector(-2, 0), nil)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 20)

        p:TakeDamage(1, 0, EntityRef(foe), 0)
        p:RemoveCollectible(102)
        local rolled = Game():GetItemPool():GetCollectible(ItemPoolType.POOL_TREASURE, true, 555, 101)
        assert(rolled == 101, "Non-holder must not upgrade rerolled collectible")
        assert(proj:Exists(), "Non-holder must not clear enemy projectiles")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_eden == nil,
            "Non-holder must not allocate empty t_eden SaveManager sub-table")
    end,

    test_self_damage_without_reroll_does_not_trigger_pulse_or_upgrade = function()
        local _, _, Registry = setup()
        registerTestItems()

        local def = Registry.GetByKey("t_eden")
        local p = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { hearts = 6, maxHearts = 6 })
        p:AddCollectible(def.itemId, 0, true)
        p:AddCollectible(102, 0, true, ItemPoolType.POOL_TREASURE)
        T.SetPoolItems(ItemPoolType.POOL_TREASURE, { 101, 103, 104 })

        local proj = T.SpawnProjectile(Vector(350, 280), Vector(-2, 0), nil)

        -- Self-damage (Blood Bank / IV Bag) does NOT remove/reroll collectibles
        p:TakeDamage(1, DamageFlag.DAMAGE_IV_BAG | DamageFlag.DAMAGE_RED_HEARTS, EntityRef(p), 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        assert(proj:Exists(), "Self-damage without collectible removal must NOT fire bullet-clearing data pulse")
        -- Subsequent unrelated pool draw should NOT be hijacked as a reroll upgrade
        local rolled = Game():GetItemPool():GetCollectible(ItemPoolType.POOL_TREASURE, true, 777, 101)
        assert(rolled == 101, "Non-reroll draw must not be upgraded")
    end,

    test_hit_reroll_upgrades_quality_plus_one_in_original_pool_and_clears_bullets = function()
        local _, Compat, Registry = setup()
        registerTestItems()

        local def = Registry.GetByKey("t_eden")
        local p = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { hearts = 6, maxHearts = 6 })
        p:AddCollectible(def.itemId, 0, true)
        p:AddCollectible(102, 0, true, ItemPoolType.POOL_TREASURE) -- Quality 1

        -- Treasure pool has Q0(101), Q2(103), Q3(104), plus invalid Quest/NoEden/Hidden/Apex items
        T.SetPoolItems(ItemPoolType.POOL_TREASURE, { 101, 103, 104, 108, 109, 110, def.itemId })

        local hostile1 = T.SpawnProjectile(Vector(100, 100), Vector(1, 0), nil)
        local hostile2 = T.SpawnProjectile(Vector(550, 400), Vector(-1, 0), nil)
        local friendly = T.SpawnProjectile(Vector(330, 280), Vector(0, 1), nil, { entityFlags = EntityFlag.FLAG_FRIENDLY })
        local cantHit = T.SpawnProjectile(Vector(340, 280), Vector(0, -1), nil, { projectileFlags = ProjectileFlags.CANT_HIT_PLAYER })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 20)

        -- Simulate hit + T. Eden reroll sequence on the same frame
        local mod = RegisterMod("SimTEdenReroll", 1)
        local upgradedId = nil
        mod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == p then
                p:RemoveCollectible(102)
                upgradedId = Game():GetItemPool():GetCollectible(ItemPoolType.POOL_TREASURE, true, 901, 101)
                p:AddCollectible(upgradedId, 0, true, ItemPoolType.POOL_TREASURE)
            end
        end, EntityType.ENTITY_PLAYER)

        p:TakeDamage(1, 0, EntityRef(foe), 0)

        assert(upgradedId ~= nil and upgradedId ~= 101, "Expected Q1 reroll to upgrade above Q0(101), got " .. tostring(upgradedId))
        assert(upgradedId == 103 or upgradedId == 104, "Expected upgrade from original POOL_TREASURE (103 or 104), got " .. tostring(upgradedId))
        assert(Compat.GetItemQuality(upgradedId) >= 2, "Expected Quality >= prev(1)+1 = 2")
        assert(not Registry.IsApexRelic(upgradedId), "Must never roll an Apex Relic")
        assert(not hostile1:Exists() and hostile1._dieCalls == 0, "Expected room-wide projectile 1 deleted via Remove()")
        assert(not hostile2:Exists() and hostile2._dieCalls == 0, "Expected room-wide projectile 2 deleted via Remove()")
        assert(friendly:Exists(), "Friendly projectile must be spared")
        assert(cantHit:Exists(), "CANT_HIT_PLAYER projectile must be spared")
    end,

    test_exhausted_original_pool_falls_back_to_high_tier_pool_never_breakfast = function()
        local _, Compat, Registry = setup()
        registerTestItems()

        local def = Registry.GetByKey("t_eden")
        local p = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { hearts = 6, maxHearts = 6 })
        p:AddCollectible(def.itemId, 0, true)
        p:AddCollectible(103, 0, true, ItemPoolType.POOL_BOSS) -- Quality 2

        -- Exhausted POOL_BOSS (only Breakfast / empty); high-tier fallback has Angel Q4(106) and Devil Q3(107)
        T.SetPoolItems(ItemPoolType.POOL_BOSS, { CollectibleType.COLLECTIBLE_BREAKFAST })
        T.SetPoolItems(ItemPoolType.POOL_ANGEL, { 106 })
        T.SetPoolItems(ItemPoolType.POOL_DEVIL, { 107 })

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 20)
        local upgradedId = nil
        local mod = RegisterMod("SimTEdenExhausted", 1)
        mod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == p then
                p:RemoveCollectible(103)
                upgradedId = Game():GetItemPool():GetCollectible(ItemPoolType.POOL_BOSS, true, 902, CollectibleType.COLLECTIBLE_BREAKFAST)
                p:AddCollectible(upgradedId, 0, true, ItemPoolType.POOL_BOSS)
            end
        end, EntityType.ENTITY_PLAYER)

        p:TakeDamage(1, 0, EntityRef(foe), 0)

        assert(upgradedId ~= CollectibleType.COLLECTIBLE_BREAKFAST, "Exhausted pool fallback must NEVER give Breakfast")
        assert(upgradedId == 106 or upgradedId == 107, "Expected high-tier pool fallback (106 or 107), got " .. tostring(upgradedId))
        assert(Compat.GetItemQuality(upgradedId) >= 3, "Expected fallback item Quality >= 3")
    end,

    test_hp_protection_lock_and_non_resurrection_of_genuine_lethal_hits = function()
        local _, _, Registry = setup()
        registerTestItems()

        local def = Registry.GetByKey("t_eden")
        local p = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { hearts = 6, maxHearts = 6, soulHearts = 2 }) -- 8 half-hearts
        p:AddCollectible(def.itemId, 0, true)
        p:AddCollectible(102, 0, true, ItemPoolType.POOL_TREASURE)
        T.SetPoolItems(ItemPoolType.POOL_TREASURE, { 103, 104 })

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 20)
        local mod = RegisterMod("SimTEdenHpLock", 1)
        mod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == p then
                p:RemoveCollectible(102)
                local rolled = Game():GetItemPool():GetCollectible(ItemPoolType.POOL_TREASURE, true, 903, 103)
                p:AddCollectible(rolled, 0, true, ItemPoolType.POOL_TREASURE)
                -- Simulate T. Eden rerolling away HP-up items down to 2 half-hearts (lost 6 half-hearts!)
                p:AddMaxHearts(-4)
                p:AddSoulHearts(-2)
            end
        end, EntityType.ENTITY_PLAYER)

        p:TakeDamage(1, 0, EntityRef(foe), 0)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)

        local totalHalf = p:GetHearts() + p:GetSoulHearts() + p:GetBoneHearts() * 2
        assert(totalHalf >= 6, "Expected HP lock >= preTotal(8) - 2 = 6 half-hearts, got " .. tostring(totalHalf))

        -- Case B: Reroll container loss attempts to kill a player who survived the hit (preTotal=2, hit=1)
        T.AdvanceFrames(100)
        p._invulnFrames = 0
        p:AddMaxHearts(-p:GetMaxHearts())
        p:AddSoulHearts(-p:GetSoulHearts() + 2) -- 2 half-hearts (1 full soul heart)
        p:AddCollectible(103, 0, true, ItemPoolType.POOL_TREASURE)

        local deathBlocked = nil
        local mod2 = RegisterMod("SimTEdenRerollDeath", 1)
        mod2:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == p then
                p:RemoveCollectible(103)
                p:AddSoulHearts(-2) -- reroll wiped HP to 0 after surviving 1-half-heart hit
                deathBlocked = T.FireCallback(ModCallbacks.MC_PRE_TRIGGER_PLAYER_DEATH, nil, p)
            end
        end, EntityType.ENTITY_PLAYER)

        p:TakeDamage(1, 0, EntityRef(foe), 0)
        assert(deathBlocked == false, "Expected HP protection lock to cancel reroll-induced death when hit itself was non-lethal")
        local savedHalf = p:GetHearts() + p:GetSoulHearts() + p:GetBoneHearts() * 2
        assert(savedHalf >= 2, "Expected minimum floor of 1 full heart (2 half-hearts), got " .. tostring(savedHalf))

        -- Case C: Genuine lethal hit (preTotal=1 half-heart, takes 1 damage) must NOT resurrect
        T.AdvanceFrames(100)
        p._invulnFrames = 0
        p:AddSoulHearts(-p:GetSoulHearts() + 1)
        p:AddCollectible(104, 0, true, ItemPoolType.POOL_TREASURE)
        local genuineDeath = nil
        local mod3 = RegisterMod("SimTEdenLethal", 1)
        mod3:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == p then
                p:RemoveCollectible(104)
                p:AddSoulHearts(-1)
                genuineDeath = T.FireCallback(ModCallbacks.MC_PRE_TRIGGER_PLAYER_DEATH, nil, p)
            end
        end, EntityType.ENTITY_PLAYER)
        p:TakeDamage(1, 0, EntityRef(foe), 0)
        assert(genuineDeath ~= false, "Must NEVER resurrect a genuinely lethal hit (preTotal <= hitDamage)")
    end,

    test_warm_continue_and_reinit_cleanup = function()
        local mod, Compat, Registry, SaveManager, Utils, GlitchKernel = setup()
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        GlitchKernel.Init(mod, {
            Compat = Compat,
            Registry = Registry,
            SaveManager = SaveManager,
            Utils = Utils,
        })
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(GlitchKernel.Key == "t_eden")
    end,
}
