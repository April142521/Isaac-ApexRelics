local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.02_magdalene"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.pool_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv(playerOpts)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local PoolManager = require("scripts.core.pool_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local MagRelic = require("scripts.items.normal.02_magdalene")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)
    Q5Vfx.Init(mod)
    PoolManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Q5Vfx = Q5Vfx,
    }
    MagRelic.Init(mod, ctx)

    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_YUM_HEART, {
        Name = "Yum Heart",
        Type = ItemType.ITEM_ACTIVE,
        Quality = 2,
        MaxCharges = 4,
    })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_THE_JAR, {
        Name = "The Jar",
        Type = ItemType.ITEM_ACTIVE,
        Quality = 1,
        MaxCharges = 0,
    })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_CHARM_VAMPIRE, {
        Name = "Charm of the Vampire",
        Type = ItemType.ITEM_PASSIVE,
        Quality = 2,
    })

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    if opts.hearts == nil then opts.hearts = 6 end
    if opts.maxHearts == nil then opts.maxHearts = 6 end
    if opts.activeItems == nil then
        opts.activeItems = { [ActiveSlot.SLOT_PRIMARY] = CollectibleType.COLLECTIBLE_YUM_HEART }
    end
    if opts.activeCharges == nil then
        opts.activeCharges = { [ActiveSlot.SLOT_PRIMARY] = 4 }
    end

    local player = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, opts)
    local chalice = Registry.GetByKey("magdalene")
    player:AddCollectible(chalice.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        MagRelic = MagRelic,
        player = player,
        chalice = chalice,
    }
end

local function useYumHeart(player)
    local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_YUM_HEART)
    T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_YUM_HEART, CollectibleType.COLLECTIBLE_YUM_HEART, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
    player:AddHearts(2)
    T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_YUM_HEART, CollectibleType.COLLECTIBLE_YUM_HEART, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
end

local function evalDamage(player)
    player.Damage = 3.5
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
    player:EvaluateItems()
    return player.Damage
end

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

return {
    test_full_hp_ground_red_hearts_convert_to_overflow_stacks = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player

        -- Full red heart (+2 half-hearts -> +1 stack)
        local hFull = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position)
        local resFull = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hFull.Variant, hFull, player, false)
        assert(resFull == false, "Expected MC_PRE_PICKUP_COLLISION to return false for consumed HEART_FULL")
        assert(not hFull:Exists(), "Expected HEART_FULL to be removed after conversion")

        local data = env.SaveManager.GetRelicData(player, "magdalene")
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 0, "Expected 1 stack, 0 remainder after HEART_FULL")

        -- Half red heart (+1 half-heart -> 1 remainder)
        local hHalf1 = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF, player.Position)
        local resHalf1 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hHalf1.Variant, hHalf1, player, false)
        assert(resHalf1 == false and not hHalf1:Exists(), "Expected HEART_HALF #1 to be consumed")
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 1, "Expected 1 stack, 1 remainder after first HEART_HALF")

        -- Second half red heart rolls over into +1 stack
        local hHalf2 = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF, player.Position)
        local resHalf2 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hHalf2.Variant, hHalf2, player, false)
        assert(resHalf2 == false and not hHalf2:Exists(), "Expected HEART_HALF #2 to be consumed")
        assert(data.overflowStacks == 2 and data.overflowHalfHearts == 0, "Expected 2 stacks, 0 remainder after second HEART_HALF")

        -- Doublepack (+4 half-hearts -> +2 stacks)
        local hDouble = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_DOUBLEPACK, player.Position)
        local resDouble = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hDouble.Variant, hDouble, player, false)
        assert(resDouble == false and not hDouble:Exists(), "Expected HEART_DOUBLEPACK to be consumed")
        assert(data.overflowStacks == 4 and data.overflowHalfHearts == 0, "Expected 4 stacks after HEART_DOUBLEPACK")

        -- Scared heart (+2 half-hearts -> +1 stack)
        local hScared = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_SCARED, player.Position)
        local resScared = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hScared.Variant, hScared, player, false)
        assert(resScared == false and not hScared:Exists(), "Expected HEART_SCARED to be consumed")
        assert(data.overflowStacks == 5 and data.overflowHalfHearts == 0, "Expected 5 stacks after HEART_SCARED")

        -- Below full HP (5/6): leave pickup to vanilla
        player._hearts = 5
        local hInjured = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position)
        local resInjured = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hInjured.Variant, hInjured, player, false)
        assert(resInjured == nil and hInjured:Exists(), "Expected HEART_FULL untouched when below full red HP")
        assert(data.overflowStacks == 5 and data.overflowHalfHearts == 0, "Expected overflow unchanged when below full red HP")

        -- Non-holder at full HP: leave pickup to vanilla
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { hearts = 6, maxHearts = 6 })
        local hOther = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, other.Position)
        local resOther = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, hOther.Variant, hOther, other, false)
        assert(resOther == nil and hOther:Exists(), "Expected non-holder collision to be ignored")
    end,

    test_full_hp_blended_heart_only_converts_when_soul_hearts_full = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, soulHearts = 0 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")

        -- Red full, soul hearts NOT full: vanilla must grant the soul heart
        local blended1 = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLENDED, player.Position)
        local res1 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, blended1.Variant, blended1, player, false)
        assert(res1 == nil and blended1:Exists(), "Expected HEART_BLENDED left to vanilla while CanPickSoulHearts() is true")
        assert((data.overflowStacks or 0) == 0 and (data.overflowHalfHearts or 0) == 0, "Expected no overflow when soul hearts not full")

        -- Red full AND soul hearts full (6 + 18 = 24): convert into +1 stack
        player:AddSoulHearts(18)
        assert(player:CanPickSoulHearts() == false, "Expected CanPickSoulHearts() == false at 24 total half-hearts")
        local blended2 = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLENDED, player.Position)
        local res2 = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, blended2.Variant, blended2, player, false)
        assert(res2 == false and not blended2:Exists(), "Expected HEART_BLENDED consumed when red and soul hearts are both full")
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 0, "Expected +1 stack from full-HP/soul HEART_BLENDED")
    end,

    test_full_hp_shop_red_heart_price_and_devil_price_handling = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, coins = 2 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")

        -- Unaffordable shop heart (price 3, coins 2): must NOT consume or charge
        local shopHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position, { price = 3 })
        local resUnafford = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, shopHeart.Variant, shopHeart, player, false)
        assert(resUnafford == nil and shopHeart:Exists(), "Expected unaffordable shop heart not consumed")
        assert(player:GetNumCoins() == 2, "Expected coins unchanged when shop heart unaffordable")
        assert((data.overflowStacks or 0) == 0, "Expected no overflow when shop heart unaffordable")

        -- Affordable shop heart (price 3, coins 5): deducts 3, consumes pickup, adds +1 stack
        player:AddCoins(3)
        local resAfford = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, shopHeart.Variant, shopHeart, player, false)
        assert(resAfford == false and not shopHeart:Exists(), "Expected affordable shop heart consumed")
        assert(player:GetNumCoins() == 2, "Expected coin price (3) deducted from 5 -> 2")
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 0, "Expected +1 stack from purchased shop heart")

        -- Duplicate collision guard on consumed pickup
        local resDup = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, shopHeart.Variant, shopHeart, player, false)
        assert(resDup == false, "Expected duplicate collision blocked")
        assert(data.overflowStacks == 1 and player:GetNumCoins() == 2, "Expected no double consumption or double charge")

        -- Devil-price heart (price < 0): skip
        local devilHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position, { price = -1 })
        local resDevil = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, devilHeart.Variant, devilHeart, player, false)
        assert(resDevil == nil and devilHeart:Exists(), "Expected devil-price heart skipped")
        assert(data.overflowStacks == 1, "Expected no overflow from skipped devil-price heart")
    end,

    test_yum_heart_overheal_accumulates_fractional_and_triggers_crimson_burst = function()
        local env = setupEnv({ hearts = 5, maxHearts = 6 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")

        local nearEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 280), 500)
        local farEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(580, 420), 500)

        -- 5/6 + Yum Heart (2) -> heals 1, overflows +1 half-heart, triggers full-room burst
        useYumHeart(player)
        assert(player:GetHearts() == 6, "Expected Yum Heart to heal player to 6/6")
        assert(data.overflowHalfHearts == 1 and data.overflowStacks == 0, "Expected +1 overflow half-heart at 5/6")
        local nearDmg0 = 500 - nearEnemy.HitPoints
        local farDmg0 = 500 - farEnemy.HitPoints
        assert(nearDmg0 > 0 and farDmg0 > 0, "Expected full-room Crimson Burst to damage both near and far enemies")
        assert(math.abs(nearDmg0 - farDmg0) < 1e-6, "Expected full-room Crimson Burst damage to be room-wide uniform")

        -- 6/6 + Yum Heart (2) -> overflows +2 half-hearts => +1 stack (1 remainder remains)
        nearEnemy.HitPoints = 500
        farEnemy.HitPoints = 500
        useYumHeart(player)
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 1, "Expected 1 stack and 1 remainder after 6/6 Yum Heart")
        local nearDmg1 = 500 - nearEnemy.HitPoints
        assert(nearDmg1 > nearDmg0, "Expected Crimson Burst damage to scale higher with overflowStacks=1 (" .. nearDmg1 .. " > " .. nearDmg0 .. ")")

        -- 5/6 + Yum Heart (2) again -> overflows +1 half-heart, carrying 1+1 -> +1 more stack (2 total, 0 remainder)
        player._hearts = 5
        useYumHeart(player)
        assert(data.overflowStacks == 2 and data.overflowHalfHearts == 0, "Expected 2 stacks and 0 remainder after fractional carry")
    end,

    test_card_sun_overheal_and_charm_vampire_passive_overheal = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")
        local farEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(570, 400), 500)

        -- The Sun at 6/6 overflows maxHearts (6 half-hearts -> +3 stacks) and triggers full-room burst
        T.FireCallback(ModCallbacks.MC_PRE_USE_CARD, Card.CARD_SUN, Card.CARD_SUN, player, 0)
        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.CARD_SUN, Card.CARD_SUN, player, 0)
        assert(data.overflowStacks == 3 and data.overflowHalfHearts == 0, "Expected +3 stacks from full-HP The Sun, got " .. tostring(data.overflowStacks))
        assert(farEnemy.HitPoints < 500, "Expected The Sun to trigger full-room Crimson Burst")

        -- Charm of the Vampire: every 13 kills at full HP converts 1 half-heart overflow
        player:AddCollectible(CollectibleType.COLLECTIBLE_CHARM_VAMPIRE, 0, true)
        for _ = 1, 13 do
            local e = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 1)
            e:Kill()
        end
        assert(data.overflowStacks == 3 and data.overflowHalfHearts == 1, "Expected +1 half-heart overflow after 13 Charm of the Vampire kills")
        for _ = 1, 13 do
            local e = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 1)
            e:Kill()
        end
        assert(data.overflowStacks == 4 and data.overflowHalfHearts == 0, "Expected rollover to 4 stacks after 26 Charm of the Vampire kills")

        -- Empty The Jar (0-charge active) must NOT fabricate free overflow stacks
        local jarRng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_THE_JAR)
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_THE_JAR, CollectibleType.COLLECTIBLE_THE_JAR, jarRng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_THE_JAR, CollectibleType.COLLECTIBLE_THE_JAR, jarRng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert(data.overflowStacks == 4 and data.overflowHalfHearts == 0, "Empty The Jar must not grant free overflow stacks")
    end,

    test_stat_scaling_uncapped_diminishing_damage_and_clamped_tear_scale = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")

        local stackPoints = { 0, 1, 4, 16, 100, 10000, 100000 }
        local damages = {}
        for i, stacks in ipairs(stackPoints) do
            data.overflowStacks = stacks
            local dmg = evalDamage(player)
            assert(isFinite(dmg), "Damage must stay finite for stacks=" .. stacks)
            damages[i] = dmg
            if i > 1 then
                assert(damages[i] > damages[i - 1], "Expected strictly increasing damage for stacks " .. stackPoints[i - 1] .. " -> " .. stacks)
            end
        end

        -- Diminishing marginal gain on equal stack step (+10 stacks: 0->10 vs 10->20)
        data.overflowStacks = 0
        local d0 = evalDamage(player)
        data.overflowStacks = 10
        local d10 = evalDamage(player)
        data.overflowStacks = 20
        local d20 = evalDamage(player)
        assert((d20 - d10) < (d10 - d0), "Expected diminishing soft-curve damage gain")

        -- Tear scale grows with stacks and clamps at visual ceiling 3.5
        data.overflowStacks = 0
        local t0 = T.SpawnTear(player.Position, Vector(0, -10), player, { scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t0)

        data.overflowStacks = 9
        local t9 = T.SpawnTear(player.Position, Vector(0, -10), player, { scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t9)
        assert(t9.Scale > t0.Scale, "Expected tear scale to grow with overflowStacks=9")

        data.overflowStacks = 10000
        local tHuge = T.SpawnTear(player.Position, Vector(0, -10), player, { scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tHuge)
        assert(isFinite(tHuge.Scale) and tHuge.Scale <= 3.5 and tHuge.Scale > t9.Scale,
            "Expected huge-stack tear scale clamped cleanly at <= 3.5, got " .. tostring(tHuge.Scale))

        local tPreHuge = T.SpawnTear(player.Position, Vector(0, -10), player, { scale = 3.8 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tPreHuge)
        assert(tPreHuge.Scale == 3.8, "Expected Chalice never to shrink an already-larger tear (>= 3.5)")

        -- Non-holder receives no damage or tear scale bonus
        local other = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { hearts = 6, maxHearts = 6 })
        assert(evalDamage(other) == 3.5, "Non-holder must not receive Chalice damage bonus")
        local tOther = T.SpawnTear(other.Position, Vector(0, -10), other, { scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tOther)
        assert(tOther.Scale == 1.0, "Non-holder must not receive Chalice tear scale bonus")
    end,

    test_periodic_crimson_ring_damages_nearby_and_removes_projectiles = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player
        local room = Game():GetRoom()
        room:SetClear(false)

        local nearEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(player.Position.X + 40, player.Position.Y), 200)
        local farEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(player.Position.X + 350, player.Position.Y), 200)
        local nearProj = T.SpawnProjectile(Vector(player.Position.X + 50, player.Position.Y), Vector(-2, 0), nearEnemy)
        local farProj = T.SpawnProjectile(Vector(player.Position.X + 350, player.Position.Y), Vector(-2, 0), farEnemy)
        local friendlyProj = T.SpawnProjectile(Vector(player.Position.X + 35, player.Position.Y), Vector(2, 0), player, {
            entityFlags = EntityFlag.FLAG_FRIENDLY,
        })
        local cantHitProj = T.SpawnProjectile(Vector(player.Position.X + 45, player.Position.Y), Vector(2, 0), player, {
            projectileFlags = ProjectileFlags.CANT_HIT_PLAYER,
        })
        local dieCalls = 0
        local origDie = nearProj.Die
        nearProj.Die = function(self, ...)
            dieCalls = dieCalls + 1
            return origDie(self, ...)
        end

        -- With 0 stacks: 95 frames must NOT pulse
        for _ = 1, 95 do
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        assert(nearEnemy.HitPoints == 200 and nearProj:Exists(), "Expected no Crimson Ring pulse at 0 stacks")

        -- Grant 1 stack: 89 frames must not pulse yet, 90th frame pulses
        env.MagRelic._Internal.AddOverflowHalfHearts(player, 2)
        for _ = 1, 89 do
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        assert(nearEnemy.HitPoints == 200 and nearProj:Exists(), "Expected ring not to fire before 90-frame interval")

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(nearEnemy.HitPoints < 200, "Expected nearby enemy damaged by Crimson Ring")
        assert(farEnemy.HitPoints == 200, "Expected far enemy outside Crimson Ring untouched")
        assert(not nearProj:Exists(), "Expected nearby enemy projectile removed by Crimson Ring")
        assert(dieCalls == 0 and nearProj._dieCalls == 0, "Crimson Ring must call proj:Remove(), NEVER proj:Die()")
        assert(friendlyProj:Exists(), "Friendly FLAG_FRIENDLY projectile must be skipped by Crimson Ring")
        assert(cantHitProj:Exists(), "CANT_HIT_PLAYER projectile must be skipped by Crimson Ring")
        assert(farProj:Exists(), "Expected far enemy projectile outside Crimson Ring untouched")

        -- Higher stacks increase radius and damage
        local rLow = env.MagRelic._Internal.TriggerCrimsonRing(player)
        env.MagRelic._Internal.AddOverflowHalfHearts(player, 30) -- +15 stacks -> 16 total
        local rHigh = env.MagRelic._Internal.TriggerCrimsonRing(player)
        assert(rHigh.radius > rLow.radius, "Expected higher stacks to expand Crimson Ring radius")
        assert(rHigh.damage > rLow.damage, "Expected higher stacks to boost Crimson Ring damage")

        -- Cleared room: periodic ticks must NOT pulse
        room:SetClear(true)
        nearEnemy.HitPoints = 200
        local clearProj = T.SpawnProjectile(Vector(player.Position.X + 40, player.Position.Y), Vector(-2, 0), nearEnemy)
        for _ = 1, 100 do
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        assert(nearEnemy.HitPoints == 200 and clearProj:Exists(), "Expected no Crimson Ring pulse in cleared room")
    end,

    test_save_and_continue_persists_overflow_state = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player

        env.MagRelic._Internal.AddOverflowHalfHearts(player, 5) -- 2 stacks, 1 remainder
        local dmgBefore = evalDamage(player)
        assert(dmgBefore > 3.5, "Expected damage bonus before Save & Continue")

        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local data = env.SaveManager.GetRelicData(player, "magdalene")
        assert(data.overflowStacks == 2 and data.overflowHalfHearts == 1, "Expected overflow state preserved after Save & Continue")
        local dmgAfter = evalDamage(player)
        assert(math.abs(dmgAfter - dmgBefore) < 1e-6, "Expected identical CACHE_DAMAGE bonus after Save & Continue")
    end,

    test_bone_hearts_effective_max_for_pickups_and_overheal = function()
        -- 3 full red containers + 1 EMPTY bone heart (hearts=6, maxHearts=6, boneHearts=1 -> effectiveMax=8)
        local env = setupEnv({ hearts = 6, maxHearts = 6, boneHearts = 1 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")

        assert(player:GetEffectiveMaxHearts() == 8, "Expected effective max hearts == 8 (6 red + 2 bone)")
        local groundHeart = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position)
        local resEmpty = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, groundHeart.Variant, groundHeart, player, false)
        assert(resEmpty == nil and groundHeart:Exists(), "Expected ground red heart NOT stolen while bone heart is empty")
        assert((data.overflowStacks or 0) == 0 and (data.overflowHalfHearts or 0) == 0, "Expected 0 overflow with empty bone heart")

        -- 3 full red containers + 1 FULL bone heart (hearts=8, maxHearts=6, boneHearts=1 -> effectiveMax=8)
        player:AddHearts(2)
        assert(player:GetHearts() == 8, "Expected full bone heart to fill player to 8/8")
        useYumHeart(player)
        assert(data.overflowStacks == 1 and data.overflowHalfHearts == 0,
            "Expected Yum Heart at 8/8 (with bone heart) to overflow exactly +2 half-hearts (+1 stack, not +2), got stacks="
            .. tostring(data.overflowStacks) .. " rem=" .. tostring(data.overflowHalfHearts))

        -- Ground red heart now converts cleanly at 8/8
        local groundHeartFull = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position)
        local resFull = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, groundHeartFull.Variant, groundHeartFull, player, false)
        assert(resFull == false and not groundHeartFull:Exists(), "Expected ground red heart consumed when red + bone hearts are full")
        assert(data.overflowStacks == 2 and data.overflowHalfHearts == 0, "Expected +1 stack from HEART_FULL at 8/8")

        -- Fallback path without GetEffectiveMaxHearts still honors GetMaxHearts + GetBoneHearts * 2
        local savedEff = EntityPlayer.GetEffectiveMaxHearts
        EntityPlayer.GetEffectiveMaxHearts = nil
        player._hearts = 6
        local groundHeartFallback = T.SpawnPickup(PickupVariant.PICKUP_HEART, HeartSubType.HEART_FULL, player.Position)
        local resFallback = T.FireCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, groundHeartFallback.Variant, groundHeartFallback, player, false)
        EntityPlayer.GetEffectiveMaxHearts = savedEff
        assert(resFallback == nil and groundHeartFallback:Exists(), "Expected fallback bone-heart calculation to block steal when empty")
    end,

    test_missing_or_stale_pre_heal_snapshot_fabricates_zero_overflow_but_bursts = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6 })
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "magdalene")
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(560, 380), 500)

        -- Direct MC_USE_ITEM(YUM_HEART) with no preceding MC_PRE_USE_ITEM
        local rng = player:GetCollectibleRNG(CollectibleType.COLLECTIBLE_YUM_HEART)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_YUM_HEART, CollectibleType.COLLECTIBLE_YUM_HEART, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert((data.overflowStacks or 0) == 0 and (data.overflowHalfHearts or 0) == 0,
            "Missing pre-heal snapshot for Yum Heart must fabricate 0 overflow")
        assert(enemy.HitPoints < 500, "Expected Crimson Burst to still trigger on Yum Heart without pre-heal snapshot")

        -- Direct MC_USE_CARD(CARD_SUN) with no preceding MC_PRE_USE_CARD
        enemy.HitPoints = 500
        T.FireCallback(ModCallbacks.MC_USE_CARD, Card.CARD_SUN, Card.CARD_SUN, player, 0)
        assert((data.overflowStacks or 0) == 0 and (data.overflowHalfHearts or 0) == 0,
            "Missing pre-heal snapshot for The Sun must fabricate 0 overflow")
        assert(enemy.HitPoints < 500, "Expected Crimson Burst to still trigger on The Sun without pre-heal snapshot")

        -- Stale MC_PRE_USE_ITEM snapshot from previous frame must fabricate 0 overflow
        enemy.HitPoints = 500
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_YUM_HEART, CollectibleType.COLLECTIBLE_YUM_HEART, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_USE_ITEM, CollectibleType.COLLECTIBLE_YUM_HEART, CollectibleType.COLLECTIBLE_YUM_HEART, rng, player, 0, ActiveSlot.SLOT_PRIMARY, 0)
        assert((data.overflowStacks or 0) == 0 and (data.overflowHalfHearts or 0) == 0,
            "Stale pre-heal snapshot from previous frame must fabricate 0 overflow")
        assert(enemy.HitPoints < 500, "Expected Crimson Burst to still trigger with stale snapshot")
    end,
}
