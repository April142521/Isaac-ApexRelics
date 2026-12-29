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
    local Jawbone = loadFresh("scripts.items.tainted.24_t_samson")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTSamson", 1)
    SaveManager.Init(mod)
    Jawbone.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Jawbone, Registry, SaveManager, mod
end

return {
    test_every_3rd_berserk_jawbone_swing_or_throw_fires_room_piercing_crimson_wave = function()
        local _Jawbone, Registry = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, {
            position = Vector(150, 260),
            damage = 5.0,
            aimDirection = Vector(1, 0),
        })
        player:AddCollectible(def.itemId, 0, true)

        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        local knife = T.SpawnKnife(KnifeVariant.DONKEY_JAWBONE, 0, player.Position, player)
        local enemyOnRay = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 260), 100)
        local enemySplash = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(380, 315), 100) -- 55px from ray (>46), 62.6px from enemyOnRay (<=65)
        local enemyFar = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 440), 100)
        local rayProj = T.SpawnProjectile(Vector(300, 275), Vector(-3, 0), enemyOnRay)

        -- Strike 1 (swing)
        knife:SetSwinging(true)
        T.TriggerKnifeUpdate(knife)
        knife:SetSwinging(false)
        T.TriggerKnifeUpdate(knife)
        T.AdvanceFrames(10)
        assert(enemyOnRay.HitPoints == 100, "1st strike must not fire 3rd-strike wave")

        -- Strike 2 (throw)
        knife:SetFlying(true)
        T.TriggerKnifeUpdate(knife)
        knife:SetFlying(false)
        T.TriggerKnifeUpdate(knife)
        T.AdvanceFrames(10)
        assert(enemyOnRay.HitPoints == 100, "2nd strike must not fire 3rd-strike wave")

        -- Strike 3 (swing) -> triggers Crimson Earth-Splitter Wave!
        knife:SetSwinging(true)
        T.TriggerKnifeUpdate(knife)

        assert(approxEqual(enemyOnRay.HitPoints, 100 - 14.0, 1e-3),
            "Expected 2.8x (14) wave damage on ray target, got HP " .. tostring(enemyOnRay.HitPoints))
        assert(enemyOnRay:HasEntityFlags(EntityFlag.FLAG_BLEED_OUT), "Wave must inflict FLAG_BLEED_OUT")
        assert(approxEqual(enemySplash.HitPoints, 100 - 4.5, 1e-3),
            "Expected 0.9x (4.5) bleed burst splash near struck foe, got HP " .. tostring(enemySplash.HitPoints))
        assert(enemyFar.HitPoints == 100, "Off-axis distant enemy must take 0 damage")
        assert(not rayProj:Exists() and rayProj._dieCalls == 0, "Wave must clear projectiles along ray via Remove()")

        local waves = {}
        for _, tr in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
            if tr:GetData().ApexJawboneWave == true then
                waves[#waves + 1] = tr
            end
        end
        assert(#waves == 1 and waves[1].Height == -23.75 and waves[1]:HasTearFlags(TearFlags.TEAR_PIERCING))
    end,

    test_berserk_poise_shield_blocks_one_real_hit_and_ignores_fake_or_invincible = function()
        local Jawbone, Registry = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, {
            position = Vector(200, 260),
            hearts = 6,
            maxHearts = 6,
        })
        player:AddCollectible(def.itemId, 0, true)

        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Jawbone.HasPoiseShield(player) == true)

        -- Fake damage does NOT consume poise shield
        player:TakeDamage(1, DamageFlag.DAMAGE_FAKE, nil, 0)
        assert(Jawbone.HasPoiseShield(player) == true, "DAMAGE_FAKE must not consume poise shield")

        -- Hit while already invincible does NOT consume poise shield
        player._invincible = true
        player:TakeDamage(1, 0, nil, 0)
        assert(Jawbone.HasPoiseShield(player) == true, "Hit during invincibility must not consume poise shield")
        player._invincible = false

        -- First real hit consumes shield, blocks damage, clears shots within 80, grants i-frames >= 45
        local nearProj = T.SpawnProjectile(Vector(250, 260), Vector(-2, 0), nil)
        local tookFirst = player:TakeDamage(1, 0, nil, 0)
        assert(tookFirst == false, "Poise shield must block first real hit")
        assert(Jawbone.HasPoiseShield(player) == false)
        assert(player:GetDamageCooldown() >= 45)
        assert(not nearProj:Exists() and nearProj._dieCalls == 0)

        -- Second real hit after i-frames clear passes through
        player._invulnFrames = 0
        local tookSecond = player:TakeDamage(1, 0, nil, 0)
        assert(tookSecond == true, "Second hit after poise shield spent must go through")
    end,

    test_non_berserk_normal_tears_spawn_piercing_jawbone_shards_without_recursion = function()
        local _Jawbone, Registry = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, { position = Vector(200, 260), damage = 4.0 })
        player:AddCollectible(def.itemId, 0, true)

        -- Fire 2 normal tears outside Berserk -> 2nd spawns 1 piercing BONE shard
        local t1 = T.SpawnTear(player.Position, Vector(10, 0), player, { damage = 4.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t1)
        local t2 = T.SpawnTear(player.Position, Vector(10, 0), player, { damage = 4.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t2)

        local shards = {}
        for _, tr in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
            if tr:GetData().ApexJawboneShard == true then
                shards[#shards + 1] = tr
            end
        end
        assert(#shards == 1, "Expected 1 jawbone shard after 2 normal tears, got " .. #shards)
        assert(shards[1].Variant == TearVariant.BONE and shards[1].Height == -23.75)
        assert(shards[1]:HasTearFlags(TearFlags.TEAR_PIERCING))
        assert(approxEqual(shards[1].CollisionDamage, 2.2, 1e-3))

        -- Feeding shard back into MC_POST_FIRE_TEAR spawns ZERO recursive shards
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, shards[1])
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, shards[1])
        local shardCountAfter = 0
        for _, tr in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
            if tr:GetData().ApexJawboneShard == true then
                shardCountAfter = shardCountAfter + 1
            end
        end
        assert(shardCountAfter == 1, "Jawbone shards must never recursively spawn more shards")
    end,

    test_berserk_end_banks_permanent_stats_and_accelerates_next_berserk_threshold = function()
        local Jawbone, Registry, SaveManager, mod = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, {
            position = Vector(200, 260),
            damage = 4.0,
            maxFireDelay = 10,
        })
        player:AddCollectible(def.itemId, 0, true)

        -- Enter Berserk, score 4 kills, exit Berserk
        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        for i = 1, 4 do
            local e = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(240 + i * 10, 260), 10)
            e:Kill()
        end
        player:GetEffects():RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player) -- second tick must not double-bank

        local rData = SaveManager.GetRelicData(player, "t_samson")
        assert(approxEqual(rData.permDamage, 0.72, 1e-4), "Expected 4 * 0.18 = 0.72 permDamage, got " .. tostring(rData.permDamage))
        assert(approxEqual(rData.permTps, 0.24, 1e-4), "Expected 4 * 0.06 = 0.24 permTps, got " .. tostring(rData.permTps))
        assert(rData.rageAccelerateStacks == 2, "Expected +2 rageAccelerateStacks, got " .. tostring(rData.rageAccelerateStacks))

        player.Damage = 4.0
        player.MaxFireDelay = 10
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 4.72, 1e-3))
        assert(player.MaxFireDelay < 10)

        -- Accelerated Berserk trigger when non-berserk damage reaches reduced threshold
        rData.rageAccelerateStacks = 10
        assert(Jawbone.GetNextBerserkThreshold(10) == 30)
        local berserkTriggered = 0
        local lastUsedSlot = nil
        mod:AddCallback(ModCallbacks.MC_USE_ITEM, function(_, id, _rng, _p, _flags, slot)
            if id == CollectibleType.COLLECTIBLE_BERSERK then
                berserkTriggered = berserkTriggered + 1
                lastUsedSlot = slot
            end
        end, CollectibleType.COLLECTIBLE_BERSERK)

        local tear = T.SpawnTear(player.Position, Vector(10, 0), player, { damage = 32.0 })
        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(340, 260), 200, { isBoss = true })
        boss:TakeDamage(32.0, 0, { Entity = tear }, 0)
        assert(berserkTriggered == 1, "Expected accelerated threshold to ignite Berserk via UseActiveItem")
        assert(lastUsedSlot == -1, "Synthetic auto-Berserk UseActiveItem MUST pass slot = -1 (not SLOT_PRIMARY), got " .. tostring(lastUsedSlot))

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, { controllerIndex = 1 })
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_samson == nil)
    end,

    test_continue_mid_berserk_does_not_regrant_free_poise_shield = function()
        local Jawbone, Registry = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, { position = Vector(200, 260) })
        player:AddCollectible(def.itemId, 0, true)

        -- Enter Berserk and spend Poise Shield
        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Jawbone.HasPoiseShield(player) == true)
        assert(player:TakeDamage(1, 0, nil, 0) == false)
        assert(Jawbone.HasPoiseShield(player) == false)

        -- Save & Continue while STILL in Berserk must NOT re-grant a free Poise Shield!
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Jawbone.HasPoiseShield(player) == false,
            "Continuing mid-Berserk must NOT re-grant a free Poise Shield")
    end,

    test_glowing_hourglass_rollback_to_zero_refreshes_cache_and_wave_uses_real_entity_ref = function()
        local _Jawbone, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_samson")
        local player = T.CreatePlayer(PlayerType.PLAYER_SAMSON_B, {
            position = Vector(150, 260),
            damage = 5.0,
            aimDirection = Vector(1, 0),
        })
        player:AddCollectible(def.itemId, 0, true)

        -- Sync non-zero permDamage, then simulate Glowing Hourglass rolling permDamage back to 0
        local rData = SaveManager.GetRelicData(player, "t_samson")
        rData.permDamage = 1.8
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        rData.permDamage = 0.0
        local evalCount = 0
        local origEval = player.EvaluateItems
        player.EvaluateItems = function(self, ...)
            evalCount = evalCount + 1
            return origEval(self, ...)
        end
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(evalCount == 1,
            "Rolling persisted permDamage back to 0 (e.g. Glowing Hourglass) must still trigger cache refresh, got evalCount=" .. evalCount)

        -- Rolling back to snapshot BEFORE relicData existed (rawR == nil) must also trigger cache refresh
        rData.permDamage = 1.8
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local pState = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(player)]
        pState.relicData.t_samson = nil
        evalCount = 0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(evalCount == 1,
            "Rolling back to pre-relicData state (rawR == nil) must still refresh cache, got evalCount=" .. evalCount)
        player.EvaluateItems = origEval

        -- Crimson Wave must pass real EntityRef
        player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local knife = T.SpawnKnife(KnifeVariant.DONKEY_JAWBONE, 0, player.Position, player)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 260), 100)
        for _ = 1, 3 do
            knife:SetSwinging(true)
            T.TriggerKnifeUpdate(knife)
            knife:SetSwinging(false)
            T.TriggerKnifeUpdate(knife)
            T.AdvanceFrames(10)
        end
        assert(foe._lastDamageSource ~= nil and foe._lastDamageSource._isEntityRef == true,
            "Crimson Wave TakeDamage must pass a real EntityRef")
    end,
}
