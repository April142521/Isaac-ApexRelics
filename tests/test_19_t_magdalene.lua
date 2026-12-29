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
    local Ardour = loadFresh("scripts.items.tainted.19_t_magdalene")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTMagdalene", 1)
    SaveManager.Init(mod)
    Ardour.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Ardour, Registry, SaveManager, mod
end

return {
    test_hug_damage_scales_with_total_red_hearts_including_decaying = function()
        local Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 10, -- 5 full hearts (2 permanent + 3 decaying)
            maxHearts = 10,
            damage = 4.0,
            position = Vector(300, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        assert(approxEqual(Ardour.GetHugDamageMult(10), 2.25, 1e-4), "Expected 2.25x hug mult at 10 half-hearts")
        assert(approxEqual(Ardour.GetHugDamageMult(24), 3.5, 1e-4), "Expected hug mult capped at 3.5x")

        -- Hug melee hit (DAMAGE_SPAWN_TEMP_HEART) scales cleanly in-place via MC_ENTITY_TAKE_DMG
        local target = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320, 260), 100)
        target:TakeDamage(10.0, DamageFlag.DAMAGE_SPAWN_TEMP_HEART, { Entity = player }, 0)
        assert(approxEqual(target.HitPoints, 100 - 22.5, 1e-3),
            "Expected 22.5 scaled hug damage (remaining 77.5 HP), got " .. tostring(target.HitPoints))

        -- Normal tear damage is NOT hug-multiplied
        local tear = T.SpawnTear(Vector(300, 260), Vector(10, 0), player, { damage = 5.0 })
        local target2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(460, 260), 100)
        target2:TakeDamage(5.0, 0, { Entity = tear }, 0)
        assert(approxEqual(target2.HitPoints, 95.0, 1e-3),
            "Regular tear damage must not receive hug multiplier, got HP " .. tostring(target2.HitPoints))
    end,

    test_hug_collision_extends_iframes_and_unleashes_heartbreak_shockwave_without_recursion = function()
        local Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 10, -- 6 decaying half-hearts -> radius 75 + 60 = 135
            maxHearts = 10,
            damage = 5.0,
            position = Vector(300, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        assert(approxEqual(Ardour.GetShockwaveRadius(6), 135.0, 1e-4))

        local hugTarget = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(315, 260), 100)
        local bystander = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(410, 260), 100) -- dist 110 <= 135
        local farEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(520, 260), 100)  -- dist 220 > 135
        local nearProj = T.SpawnProjectile(Vector(360, 260), Vector(-2, 0), bystander)
        local farProj = T.SpawnProjectile(Vector(520, 260), Vector(-2, 0), farEnemy)

        T.TriggerPlayerCollision(player, hugTarget, false)

        assert(player:GetDamageCooldown() >= 45, "Expected hug collision to extend i-frames >= 45")
        assert(not nearProj:Exists() and nearProj._dieCalls == 0, "Shockwave must delete nearby shots via Remove()")
        assert(farProj:Exists(), "Distant projectile outside shockwave radius must remain")
        local expectedShockDmg = 5.0 * (1.2 + 6 * 0.12) -- 9.6
        assert(approxEqual(bystander.HitPoints, 100 - expectedShockDmg, 1e-3),
            "Expected bystander to take single shockwave hit (" .. expectedShockDmg .. "), got HP " .. tostring(bystander.HitPoints))
        assert(approxEqual(farEnemy.HitPoints, 100, 1e-3), "Far enemy must take 0 shockwave damage")
    end,

    test_decaying_hearts_scale_move_speed_and_respect_birthright = function()
        local Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 4, -- 2 permanent hearts, 0 decaying
            maxHearts = 10,
            moveSpeed = 1.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.MoveSpeed = 1.0
        player:AddCacheFlags(CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
        assert(approxEqual(player.MoveSpeed, 1.0, 1e-4), "Expected +0 speed at 0 decaying hearts")

        -- Raise to 10 half-hearts (6 decaying -> +0.24 speed)
        player:AddHearts(6)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.MoveSpeed = 1.0
        player:AddCacheFlags(CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
        assert(approxEqual(player.MoveSpeed, 1.24, 1e-4), "Expected +0.24 speed for 6 decaying half-hearts, got " .. tostring(player.MoveSpeed))

        -- With Birthright, permanent threshold rises to 6 -> 10 half-hearts means 4 decaying (+0.16)
        player:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        assert(Ardour.GetDecayingHalfHearts(player) == 4)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player.MoveSpeed = 1.0
        player:AddCacheFlags(CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
        assert(approxEqual(player.MoveSpeed, 1.16, 1e-4), "Expected +0.16 speed with Birthright, got " .. tostring(player.MoveSpeed))
    end,

    test_boss_and_high_hp_damage_shakes_loose_temporary_red_hearts = function()
        local _Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 6,
            maxHearts = 10,
            damage = 5.0,
            position = Vector(200, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local tear = T.SpawnTear(player.Position, Vector(10, 0), player, { damage = 25.0 })
        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(360, 260), 300, { isBoss = true, maxHp = 300 })
        -- Boss threshold = clamp(300 * 0.14 = 42, 35, 110) = 42

        boss:TakeDamage(25.0, 0, { Entity = tear }, 0)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART) == 0,
            "Should not drop heart before reaching threshold")

        boss:TakeDamage(25.0, 0, { Entity = tear }, 0) -- cumulative 50 >= 42 -> drops 1 temp half heart
        local hearts = Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART)
        assert(#hearts == 1, "Expected 1 shaken temporary heart on crossing boss threshold, got " .. #hearts)
        assert(hearts[1].SubType == HeartSubType.HEART_HALF, "Expected HEART_HALF subtype")
        assert(hearts[1].Timeout == 90, "Expected temporary heart Timeout == 90, got " .. tostring(hearts[1].Timeout))

        -- Low-HP enemy (MaxHitPoints = 20) does NOT shake loose hearts
        local weak = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 20, { maxHp = 20 })
        weak:TakeDamage(15.0, 0, { Entity = tear }, 0)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART) == 1)

        -- High-HP non-boss (MaxHitPoints = 80, threshold = 36) shakes loose a temporary heart
        T.AdvanceFrames(20)
        local tank = T.AddEnemy(EntityType.ENTITY_CLOTTY, 0, Vector(460, 260), 80, { maxHp = 80 })
        tank:TakeDamage(40.0, 0, { Entity = tear }, 0)
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART) == 2,
            "Expected high-HP enemy to drop temporary heart upon crossing threshold")
    end,

    test_non_holder_isolation_and_warm_continue_reset = function()
        local _Ardour, _Registry, SaveManager = setupModule()
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 10,
            maxHearts = 10,
            moveSpeed = 1.0,
            position = Vector(300, 260),
        })
        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(310, 260), 200, { isBoss = true, maxHp = 200 })

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, nonHolder)
        nonHolder:AddCacheFlags(CacheFlag.CACHE_SPEED)
        nonHolder:EvaluateItems()
        assert(approxEqual(nonHolder.MoveSpeed, 1.0, 1e-4))

        boss:TakeDamage(50.0, DamageFlag.DAMAGE_SPAWN_TEMP_HEART, { Entity = nonHolder }, 0)
        assert(approxEqual(boss.HitPoints, 150.0, 1e-3), "Non-holder must not scale hug damage")
        assert(#Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART) == 0)

        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_magdalene == nil,
            "Non-holder must not allocate empty SaveManager relicData")

        -- Warm Continue cycle cleanly clears state without throwing
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
    end,

    test_pre_collision_never_preempts_damage_or_grants_infinite_invincibility = function()
        local _Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 10,
            maxHearts = 10,
            damage = 5.0,
            position = Vector(300, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(315, 260), 100)

        -- MC_PRE_PLAYER_COLLISION MUST NOT set i-frames before vanilla collision/hug runs!
        T.FireCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, 0, player, foe, false)
        assert(player:GetDamageCooldown() == 0,
            "MC_PRE_PLAYER_COLLISION must never grant i-frames before vanilla contact/hug resolves")

        -- After full collision (PRE -> POST), extended i-frames (45f) are granted once
        T.TriggerPlayerCollision(player, foe, false)
        assert(player:GetDamageCooldown() >= 45)

        -- Re-colliding 20 frames later while 25 frames of i-frames remain MUST NOT refresh cooldown to 45 (prevents infinite god-mode!)
        T.AdvanceFrames(20)
        player._invulnFrames = 25
        T.TriggerPlayerCollision(player, foe, false)
        assert(player:GetDamageCooldown() == 25,
            "Colliding during active i-frames must NOT reset cooldown to 45 (infinite invincibility bug), got " .. tostring(player:GetDamageCooldown()))

        -- Non-hug swinging knife melee (1.0.12e drops extraSource) must NOT get 3.5x hug scaling!
        local knife = T.SpawnKnife(KnifeVariant.MOMS_KNIFE, 0, player.Position, player, { swinging = true })
        local target = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 260), 100)
        target:TakeDamage(10.0, 0, { Entity = player }, 0)
        assert(approxEqual(target.HitPoints, 90.0, 1e-3),
            "Active swinging knife melee must NOT receive hug damage multiplier, got HP " .. tostring(target.HitPoints))
        knife:Remove()
    end,

    test_hug_entity_take_dmg_does_not_mutate_iframes_synchronously_and_uses_real_entity_ref = function()
        local _Ardour, Registry = setupModule()
        local def = Registry.GetByKey("t_magdalene")
        local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE_B, {
            hearts = 10,
            maxHearts = 10,
            damage = 5.0,
            position = Vector(300, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local hugTarget = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(315, 260), 100)
        local bystander = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(390, 260), 100)

        -- Simulate real collision sequence: MC_PRE_PLAYER_COLLISION -> MC_ENTITY_TAKE_DMG -> MC_POST_PLAYER_COLLISION
        T.FireCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, 0, player, hugTarget, false)
        assert(player:GetDamageCooldown() == 0)

        hugTarget:TakeDamage(10.0, DamageFlag.DAMAGE_SPAWN_TEMP_HEART, EntityRef(player), 0)
        -- MC_ENTITY_TAKE_DMG must NOT synchronously set player i-frames before MC_POST_PLAYER_COLLISION runs!
        assert(player:GetDamageCooldown() == 0,
            "MC_ENTITY_TAKE_DMG must NOT mutate DamageCooldown before MC_POST_PLAYER_COLLISION resolves, got " .. tostring(player:GetDamageCooldown()))
        assert(bystander._lastDamageSource ~= nil and bystander._lastDamageSource._isEntityRef == true,
            "Shockwave TakeDamage must pass a real EntityRef constructed from callable-table EntityRef")
        local hpAfterTakeDmg = bystander.HitPoints

        -- Now MC_POST_PLAYER_COLLISION completes: grants 45f i-frames without double-blasting bystander!
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, 0, player, hugTarget, false)
        assert(player:GetDamageCooldown() >= 45,
            "MC_POST_PLAYER_COLLISION must still grant >=45f i-frames even when shockwave already fired in MC_ENTITY_TAKE_DMG")
        assert(approxEqual(bystander.HitPoints, hpAfterTakeDmg, 1e-4),
            "MC_POST_PLAYER_COLLISION must NOT double-blast bystander on the same hug collision")

        -- Lethal one-shot hug (enemy dies inside MC_ENTITY_TAKE_DMG BEFORE MC_POST_PLAYER_COLLISION fires)
        -- MUST still grant >=45f extended i-frames!
        T.AdvanceFrames(60)
        player._invulnFrames = 0
        local fragile = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(315, 260), 15)
        T.FireCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, 0, player, fragile, false)
        fragile:TakeDamage(10.0, DamageFlag.DAMAGE_SPAWN_TEMP_HEART, EntityRef(player), 0)
        assert(fragile:IsDead() == true, "Expected boosted hug to one-shot 15-HP enemy")
        assert(player:GetDamageCooldown() == 0, "I-frames must remain 0 until MC_POST_PLAYER_COLLISION")
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_COLLISION, 0, player, fragile, false)
        assert(player:GetDamageCooldown() >= 45,
            "Lethal one-shot hug must STILL grant >=45f extended i-frames in MC_POST_PLAYER_COLLISION, got " .. tostring(player:GetDamageCooldown()))
    end,
}
