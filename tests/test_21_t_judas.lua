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
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_DARK_ARTS, {
        Name = "Dark Arts",
        Type = ItemType.ITEM_ACTIVE,
        MaxCharges = 180,
        ChargeType = 1,
    })
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    local SaveManager = loadFresh("scripts.core.save_manager")
    local Utils = loadFresh("scripts.core.utils")
    local Nightfall = loadFresh("scripts.items.tainted.21_t_judas")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTJudas", 1)
    SaveManager.Init(mod)
    Nightfall.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Nightfall, Registry, SaveManager, mod
end

return {
    test_dark_arts_timed_charge_refund_in_pocket_slot_scales_60_to_100_without_overcharge = function()
        local Nightfall, Registry = setupModule()
        local def = Registry.GetByKey("t_judas")
        local player = T.CreatePlayer(PlayerType.PLAYER_JUDAS_B, {
            position = Vector(200, 260),
            damage = 4.0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_DARK_ARTS },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        player:AddCollectible(def.itemId, 0, true)

        assert(approxEqual(Nightfall.ComputeRefundRatio(0, 0), 0.0, 1e-4))
        assert(approxEqual(Nightfall.ComputeRefundRatio(1, 0), 0.60, 1e-4))
        assert(approxEqual(Nightfall.ComputeRefundRatio(2, 0), 0.80, 1e-4))
        assert(approxEqual(Nightfall.ComputeRefundRatio(5, 0), 1.00, 1e-4))
        assert(approxEqual(Nightfall.ComputeRefundRatio(0, 5), 0.60, 1e-4))
        assert(approxEqual(Nightfall.ComputeRefundRatio(0, 12), 1.00, 1e-4))

        -- Dash 1: kill 1 -> 60% (108), kill 2 -> 80% (144), kill 3+ -> 100% (180), never overcharges
        player:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        player:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)

        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(215, 260), 10)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(225, 260), 10)
        local e3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(235, 260), 10)
        local e4 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(245, 260), 10)

        e1:Kill()
        assert(player:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 108,
            "Expected 60% timed charge refund (108/180), got " .. tostring(player:GetActiveCharge(ActiveSlot.SLOT_POCKET)))
        e2:Kill()
        assert(player:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 144,
            "Expected incremental 80% refund (144/180), got " .. tostring(player:GetActiveCharge(ActiveSlot.SLOT_POCKET)))
        e3:Kill()
        e4:Kill()
        assert(player:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 180,
            "Expected charge capped strictly at 180 (100%), got " .. tostring(player:GetActiveCharge(ActiveSlot.SLOT_POCKET)))

        -- End dash 1 and start dash 2: absorb 5 projectiles -> 60% refund (108/180)
        player:GetEffects():RemoveNullEffect(NullItemID.ID_DARK_ARTS, 1)
        T.AdvanceFrames(35)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        player:SetActiveCharge(0, ActiveSlot.SLOT_POCKET)
        player:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        player:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)
        for i = 1, 4 do
            local proj = T.SpawnProjectile(Vector(210 + i * 4, 260), Vector(-2, 0), nil)
            T.TriggerEntityRemove(proj)
        end
        assert(player:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 0,
            "4 absorbed projectiles must not trigger refund yet")
        local p5 = T.SpawnProjectile(Vector(220, 260), Vector(-2, 0), nil)
        T.TriggerEntityRemove(p5)
        assert(player:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 108,
            "5th absorbed projectile must immediately refund 60% (108/180), got " .. tostring(player:GetActiveCharge(ActiveSlot.SLOT_POCKET)))
    end,

    test_shadow_verdict_damage_buff_decays_at_half_speed = function()
        local _Nightfall, Registry = setupModule()
        local def = Registry.GetByKey("t_judas")
        local player = T.CreatePlayer(PlayerType.PLAYER_JUDAS_B, {
            position = Vector(200, 260),
            damage = 4.0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_DARK_ARTS },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        player:AddCollectible(def.itemId, 0, true)

        player:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        player:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)
        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(210, 260), 10)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(220, 260), 10)
        e1:Kill()
        e2:Kill()
        player:GetEffects():RemoveNullEffect(NullItemID.ID_DARK_ARTS, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        player.Damage = 4.0
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        local peakDmg = player.Damage
        assert(peakDmg > 6.0, "Expected significant Shadow Verdict damage bonus, got " .. tostring(peakDmg))

        -- Halfway through 360f slow decay (180f elapsed), ~50% bonus remains
        T.AdvanceFrames(180)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.Damage = 4.0
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        local midBonus = player.Damage - 4.0
        local peakBonus = peakDmg - 4.0
        assert(midBonus > peakBonus * 0.40 and midBonus < peakBonus * 0.65,
            "Expected half-speed decay (~50% at 180f), got " .. tostring(midBonus) .. " vs peak " .. tostring(peakBonus))

        -- Past 360f -> fully decayed back to base
        T.AdvanceFrames(200)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.Damage = 4.0
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 4.0, 1e-3), "Expected buff decayed to 0 after 360f, got " .. tostring(player.Damage))
    end,

    test_shadow_echo_delayed_double_slash_and_bounded_contagious_blast = function()
        local _Nightfall, Registry = setupModule()
        local def = Registry.GetByKey("t_judas")
        local player = T.CreatePlayer(PlayerType.PLAYER_JUDAS_B, {
            position = Vector(100, 260),
            damage = 5.0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_DARK_ARTS },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        player:AddCollectible(def.itemId, 0, true)

        -- Dash from (100,260) to (300,260)
        player:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        player:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)
        for step = 1, 5 do
            T.AdvanceFrames(3)
            player.Position = Vector(100 + step * 40, 260)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        -- End dash
        player:GetEffects():RemoveNullEffect(NullItemID.ID_DARK_ARTS, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        -- Place enemies: A on path (dies to 2x slash -> blasts B -> B dies -> blasts C -> stops), D far away
        local enemyA = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 275), 15)
        local enemyB = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 275), 8)   -- dist 60 from A
        local enemyC = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 275), 50)  -- dist 70 from B
        local enemyD = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(540, 275), 50)  -- far
        local projNearA = T.SpawnProjectile(Vector(220, 275), Vector(0, 2), enemyB)

        -- 29 frames later: echo has NOT fired yet
        T.AdvanceFrames(29)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(enemyA.HitPoints == 15, "Delayed slash must wait full 30f (1s)")

        -- 30th frame: delayed 2x slash executes + bounded contagion blast
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(enemyA:IsDead(), "Enemy A on dash path must die to 2x delayed shadow slash")
        assert(not projNearA:Exists() and projNearA._dieCalls == 0, "Contagious shadow blast must clear shots via Remove()")
        assert(enemyB:IsDead(), "Enemy B near A must die to depth-1 contagious shadow blast")
        assert(enemyC.HitPoints < 50, "Enemy C near B must take depth-2 contagious shadow blast damage")
        assert(enemyD.HitPoints == 50, "Distant Enemy D must take 0 damage")
    end,

    test_room_change_cancels_pending_echoes_and_non_holder_isolation = function()
        local _Nightfall, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_judas")
        local holder = T.CreatePlayer(PlayerType.PLAYER_JUDAS_B, {
            position = Vector(100, 260),
            damage = 5.0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_DARK_ARTS },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        holder:AddCollectible(def.itemId, 0, true)

        holder:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        holder:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)
        holder.Position = Vector(260, 260)
        holder:GetEffects():RemoveNullEffect(NullItemID.ID_DARK_ARTS, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, holder)

        -- Change room before 30f elapses -> pending echo must be discarded
        T.TriggerPreChangeRoom()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        local nextRoomEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(180, 260), 40)
        T.AdvanceFrames(35)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, holder)
        assert(nextRoomEnemy.HitPoints == 40, "Stale shadow echo must not damage enemies in next room")

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_JUDAS_B, {
            controllerIndex = 1,
            position = Vector(100, 260),
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_DARK_ARTS },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        nonHolder:UseActiveItem(CollectibleType.COLLECTIBLE_DARK_ARTS, 0, ActiveSlot.SLOT_POCKET)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(110, 260), 10)
        foe:Kill()
        assert(nonHolder:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 0, "Non-holder must not receive charge refund")
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_judas == nil)
    end,
}
