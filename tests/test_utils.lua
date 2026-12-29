local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

return {
    test_get_ptr_hash_and_entity_key_uniqueness = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        assert(Utils.GetPtrHash(nil) == 0, "Expected GetPtrHash(nil) == 0")
        assert(Utils.GetEntityKey(nil) == "0:0", "Expected GetEntityKey(nil) == '0:0'")

        local e1 = { Index = 10, InitSeed = 1001 }
        local e2 = { Index = 10, InitSeed = 1002 }
        local e3 = { Index = 11, InitSeed = 1001 }

        assert(Utils.GetPtrHash(e1) == 10)
        assert(Utils.GetEntityKey(e1) == "10:1001")
        assert(Utils.GetEntityKey(e1) ~= Utils.GetEntityKey(e2), "Same Index with different InitSeed must differ")
        assert(Utils.GetEntityKey(e1) ~= Utils.GetEntityKey(e3), "Different Index with same InitSeed must differ")

        -- Composite key works with real mock entities too
        local n1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(100, 100), 20)
        local n2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(120, 100), 20)
        assert(Utils.GetEntityKey(n1) ~= Utils.GetEntityKey(n2))
    end,

    test_is_hostile_enemy_filters_dead_friendly_and_non_vulnerable = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(100, 100))
        local tear = T.SpawnTear(Vector(100, 100), Vector(1, 0), player)
        local hostile = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 200), 20)
        local friendly = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(220, 200), 20, {
            entityFlags = EntityFlag.FLAG_FRIENDLY,
        })
        local dead = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(240, 200), 20)
        dead:Kill()
        local removed = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 200), 20)
        removed:Remove()
        local invuln = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 200), 20)
        invuln.IsVulnerableEnemy = function() return false end
        local inactive = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 200), 20)
        inactive.IsActiveEnemy = function() return false end

        assert(Utils.IsHostileEnemy(nil) == false)
        assert(Utils.IsHostileEnemy(player) == false)
        assert(Utils.IsHostileEnemy(pickup) == false)
        assert(Utils.IsHostileEnemy(tear) == false)
        assert(Utils.IsHostileEnemy(hostile) == true, "Expected living vulnerable enemy to be hostile")
        assert(Utils.IsHostileEnemy(friendly) == false, "Expected FLAG_FRIENDLY enemy to be excluded")
        assert(Utils.IsHostileEnemy(dead) == false, "Expected dead enemy to be excluded")
        assert(Utils.IsHostileEnemy(removed) == false, "Expected removed enemy to be excluded")
        assert(Utils.IsHostileEnemy(invuln) == false, "Expected non-vulnerable enemy to be excluded")
        assert(Utils.IsHostileEnemy(inactive) == false, "Expected inactive enemy to be excluded")
    end,

    test_clear_enemy_projectiles_removes_only_hostile_in_radius_without_die = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local center = Vector(320, 280)
        local p1 = T.SpawnProjectile(Vector(350, 280), Vector(-1, 0), nil)
        local p2 = T.SpawnProjectile(Vector(290, 280), Vector(1, 0), nil)
        local pFar = T.SpawnProjectile(Vector(500, 280), Vector(-1, 0), nil)
        local pCantHit = T.SpawnProjectile(Vector(330, 280), Vector(0, 1), nil, {
            projectileFlags = ProjectileFlags.CANT_HIT_PLAYER,
        })
        local pFriendly = T.SpawnProjectile(Vector(310, 280), Vector(0, -1), nil, {
            entityFlags = EntityFlag.FLAG_FRIENDLY,
        })

        local removedCount = Utils.ClearEnemyProjectiles(center, 80)
        assert(removedCount == 2, "Expected 2 hostile projectiles removed, got " .. tostring(removedCount))
        assert(not p1:Exists() and p1._dieCalls == 0, "Projectile 1 must be deleted via Remove(), not Die()")
        assert(not p2:Exists() and p2._dieCalls == 0, "Projectile 2 must be deleted via Remove(), not Die()")
        assert(pFar:Exists(), "Out-of-radius projectile must remain")
        assert(pCantHit:Exists(), "CANT_HIT_PLAYER projectile must be spared")
        assert(pFriendly:Exists(), "FLAG_FRIENDLY projectile must be spared")
    end,

    test_add_flat_tears_formula_floor_and_never_slows_fast_builds = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local p = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { maxFireDelay = 10 })
        Utils.AddFlatTears(p, 1.0)
        local expectedTps = (30.0 / 11.0) + 1.0
        local expectedDelay = (30.0 / expectedTps) - 1.0
        assert(approxEqual(p.MaxFireDelay, expectedDelay, 1e-4), "Expected MaxFireDelay " .. expectedDelay .. ", got " .. tostring(p.MaxFireDelay))

        -- Extreme bonus clamps strictly at -0.75
        Utils.AddFlatTears(p, 500.0)
        assert(approxEqual(p.MaxFireDelay, -0.75, 1e-6), "Expected floor clamp at -0.75, got " .. tostring(p.MaxFireDelay))

        -- Faster-than-cap build (>120 TPS, MaxFireDelay = -0.9) is NEVER slowed
        local fast = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { maxFireDelay = -0.9 })
        Utils.AddFlatTears(fast, 5.0)
        assert(approxEqual(fast.MaxFireDelay, -0.9, 1e-6), "Must never slow faster builds")

        -- Zero/negative/nil flatTps is a no-op
        local steady = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { maxFireDelay = 8 })
        Utils.AddFlatTears(steady, 0)
        Utils.AddFlatTears(steady, -2)
        Utils.AddFlatTears(steady, nil)
        assert(steady.MaxFireDelay == 8)
    end,

    test_safe_spawn_tear_sets_airborne_height_and_stats = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local pos = Vector(200, 220)
        local vel = Vector(8, -2)
        local tear = Utils.SafeSpawnTear(player, TearVariant.STONE, pos, vel, 12.5, 1.4)

        assert(tear ~= nil and tear:Exists(), "Expected spawned tear")
        assert(tear.Variant == TearVariant.STONE)
        assert(tear.Height == -23.75, "Expected airborne Height == -23.75, got " .. tostring(tear.Height))
        assert(tear.FallingSpeed == 0, "Expected FallingSpeed == 0, got " .. tostring(tear.FallingSpeed))
        assert(tear.CollisionDamage == 12.5)
        assert(tear.Scale == 1.4)
        assert(tear.SpawnerEntity == player)
        assert(tear.Position.X == 200 and tear.Position.Y == 220)
        assert(tear.Velocity.X == 8 and tear.Velocity.Y == -2)
    end,

    test_screen_render_pos_and_water_reflect_pass = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")
        local room = Game():GetRoom()

        T.SetRenderScrollOffset(Vector(15, 25))
        local pos = Utils.GetScreenRenderPos(room, Vector(200, 150), Vector(5, -10))
        assert(pos ~= nil)
        assert(pos.X == 190 and pos.Y == 115, "Expected (200+5-15, 150-10-25) == (190, 115), got " .. tostring(pos))

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        assert(Utils.IsWaterReflectPass(room) == false)
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        assert(Utils.IsWaterReflectPass(room) == true)
        assert(Utils.IsWaterReflectPass(nil) == false)
    end,

    test_play_sound_and_has_relic = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Registry = loadFresh("scripts.core.registry")
        local Utils = loadFresh("scripts.core.utils")
        Registry.ResolveItemIds()

        Utils.PlaySound(SoundEffect.SOUND_HOLY, 0.8, 1.2)
        Utils.PlaySound(0, 1, 1)
        Utils.PlaySound(-1, 1, 1)
        Utils.PlaySound(nil, 1, 1)
        local played = T.GetSfxPlayed()
        assert(#played == 1)
        assert(played[1].id == SoundEffect.SOUND_HOLY)
        assert(approxEqual(played[1].volume, 0.8, 1e-6))
        assert(approxEqual(played[1].pitch, 1.2, 1e-6))

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local hasBefore, defBefore = Utils.HasRelic(player, "isaac", Registry)
        assert(hasBefore == false and defBefore == nil)

        local isaacDef = Registry.GetByKey("isaac")
        player:AddCollectible(isaacDef.itemId, 0, true)
        local hasAfter, defAfter = Utils.HasRelic(player, "isaac", Registry)
        assert(hasAfter == true and defAfter == isaacDef)

        local hasMissing, defMissing = Utils.HasRelic(player, "nonexistent", Registry)
        assert(hasMissing == false and defMissing == nil)
    end,

    test_mock_enums_and_unique_callbacks = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

        -- EntityFlag parity
        assert(EntityFlag.FLAG_FREEZE == (1 << 5))
        assert(EntityFlag.FLAG_POISON == (1 << 6))
        assert(EntityFlag.FLAG_SLOW == (1 << 7))
        assert(EntityFlag.FLAG_CHARM == (1 << 8))
        assert(EntityFlag.FLAG_CONFUSION == (1 << 9))
        assert(EntityFlag.FLAG_MIDAS_FREEZE == (1 << 10))
        assert(EntityFlag.FLAG_FEAR == (1 << 11))
        assert(EntityFlag.FLAG_BURN == (1 << 12))
        assert(EntityFlag.FLAG_BLEED_OUT == (1 << 27))
        assert(EntityFlag.FLAG_WEAKNESS == (1 << 28))
        assert(EntityFlag.FLAG_FRIENDLY == (1 << 29))

        -- Variants & prices
        assert(TearVariant.BLUE == 0 and TearVariant.BLOOD == 1 and TearVariant.SCHYTHE == 8 and TearVariant.COIN == 20 and TearVariant.STONE == 22)
        assert(FamiliarVariant.DEAD_BIRD == 14 and FamiliarVariant.FLY_ORBITAL == 33 and FamiliarVariant.BLUE_FLY == 43)
        assert(PickupPrice.PRICE_ONE_HEART == -1 and PickupPrice.PRICE_TWO_HEARTS == -2 and PickupPrice.PRICE_FREE == -1000)
        assert(LaserVariant.THICK_RED == 1 and LaserVariant.THIN_RED == 2 and LaserVariant.GIANT_RED == 6 and LaserVariant.BRIM_TECH == 9 and LaserVariant.THICKER_RED == 11)
        assert(SlotVariant.SLOT_MACHINE == 1 and SlotVariant.BLOOD_DONATION_MACHINE == 2 and SlotVariant.SHOP_RESTOCK_MACHINE == 10 and SlotVariant.BATTERY_BUM == 13 and SlotVariant.CRANE_GAME == 16 and SlotVariant.ROTTEN_BEGGAR == 18)
        assert(EffectVariant.BLOOD_EXPLOSION == 2 and EffectVariant.ROCK_PARTICLE == 4 and EffectVariant.POOF01 == 15 and EffectVariant.CRACK_THE_SKY == 19 and EffectVariant.CREEP_RED == 22 and EffectVariant.PLAYER_CREEP_HOLYWATER_TRAIL == 54 and EffectVariant.DICE_FLOOR == 76)

        -- Verified vanilla items / cards / tear flags / pills
        assert(CollectibleType.COLLECTIBLE_BLOODY_LUST == 157)
        assert(CollectibleType.COLLECTIBLE_HEAD_OF_THE_KEEPER == 429)
        assert(CollectibleType.COLLECTIBLE_OCULAR_RIFT == 606)
        assert(CollectibleType.COLLECTIBLE_KNOCKOUT_DROPS == 637)
        assert(Card.CARD_HIGH_PRIESTESS == 3 and Card.CARD_REVERSE_WHEEL_OF_FORTUNE == 66)
        assert(TearFlags.TEAR_EXPLOSIVE == (1 << 12) and TearFlags.TEAR_BURN == (1 << 22))
        assert(PillEffect.PILLEFFECT_HEALTH_DOWN == 6 and PillEffect.PILLEFFECT_HEALTH_UP == 7 and PillEffect.PILLEFFECT_POWER == 36)

        -- All ModCallbacks values must be unique (no silent ID collisions)
        local seen = {}
        local requiredCallbacks = {
            "MC_POST_ENTITY_TAKE_DMG",
            "MC_POST_PLAYER_ADD_HEARTS",
            "MC_PRE_USE_PILL",
            "MC_GET_SHOP_ITEM_PRICE",
            "MC_POST_PICKUP_SHOP_PURCHASE",
            "MC_POST_DEVIL_CALCULATE",
            "MC_POST_SLOT_UPDATE",
            "MC_POST_GRID_ENTITY_POOP_UPDATE",
            "MC_POST_GRID_ENTITY_SPAWN",
            "MC_POST_FIRE_BRIMSTONE",
            "MC_POST_LASER_COLLISION",
            "MC_PRE_LASER_UPDATE",
            "MC_PRE_PLAYER_REVIVE",
            "MC_TRIGGER_PLAYER_DEATH_POST_CHECK_REVIVES",
            "MC_POST_TEAR_DEATH",
        }
        for _, name in ipairs(requiredCallbacks) do
            assert(type(ModCallbacks[name]) == "number", "Missing ModCallbacks." .. name)
        end
        for name, id in pairs(ModCallbacks) do
            assert(seen[id] == nil, "Duplicate ModCallbacks ID " .. tostring(id) .. " for " .. name .. " and " .. tostring(seen[id]))
            seen[id] = name
        end
    end,

    test_mock_helpers_laser_slot_poop_pill_card_flies_statuses_and_triggers = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local mod = RegisterMod("UtilsTestMod", 1)
        local events = {}

        mod:AddCallback(ModCallbacks.MC_POST_SLOT_UPDATE, function(_, slot) events.slot = slot end)
        mod:AddCallback(ModCallbacks.MC_POST_FIRE_BRIMSTONE, function(_, laser) events.brim = laser end)
        mod:AddCallback(ModCallbacks.MC_POST_LASER_COLLISION, function(_, laser, collider) events.laserCol = { laser, collider } end)
        mod:AddCallback(ModCallbacks.MC_POST_GRID_ENTITY_POOP_UPDATE, function(_, poop) events.poop = poop end)
        mod:AddCallback(ModCallbacks.MC_POST_GRID_ENTITY_SPAWN, function(_, grid) events.gridSpawn = grid end)
        mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_REVIVE, function(_, p) events.preRevive = p end)
        mod:AddCallback(ModCallbacks.MC_POST_PLAYER_REVIVE, function(_, p) events.postRevive = p end)
        mod:AddCallback(ModCallbacks.MC_POST_PICKUP_SHOP_PURCHASE, function(_, pk, p, spent) events.purchase = { pk, p, spent } end)
        mod:AddCallback(ModCallbacks.MC_POST_DEVIL_CALCULATE, function(_, chance) events.devilChance = chance; return 0.75 end)

        local player = T.CreatePlayer(PlayerType.PLAYER_CAIN)
        local npc = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(250, 200), 50, { isBoss = true })
        assert(npc:IsBoss() == true)

        -- Laser + EntityLaser.ShootAngle
        local l1 = T.SpawnLaser(LaserVariant.THICK_RED, player.Position, 0, player, { timeout = 12 })
        local l2 = EntityLaser.ShootAngle(LaserVariant.THIN_RED, player.Position, 90, 15, Vector.Zero, player)
        assert(l1:Exists() and l2:Exists() and l2.Angle == 90 and l2.Timeout == 15)
        T.TriggerBrimstone(l1)
        T.TriggerLaserCollision(l1, npc)
        assert(events.brim == l1)
        assert(events.laserCol[1] == l1 and events.laserCol[2] == npc)

        -- Slot
        local slot = T.SpawnSlot(SlotVariant.SLOT_MACHINE, Vector(300, 300))
        assert(slot:Exists() and slot.Variant == SlotVariant.SLOT_MACHINE)
        T.TriggerSlotUpdate(slot)
        assert(events.slot == slot)

        -- Poop + DestroyGrid
        local room = Game():GetRoom()
        local poop = T.AddPoop(Vector(160, 200))
        assert(poop ~= nil and events.gridSpawn == poop)
        T.TriggerPoopUpdate(poop)
        assert(events.poop == poop)
        assert(room:DestroyGrid(poop:GetGridIndex(), true) == true)
        assert(poop.State == 1000)

        -- Shop / Devil / Revive triggers
        local shopItem = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(320, 260), { price = 15 })
        assert(shopItem.Price == 15)
        T.TriggerShopPurchase(shopItem, player, 15)
        assert(events.purchase[1] == shopItem and events.purchase[2] == player and events.purchase[3] == 15)
        assert(T.TriggerDevilCalculate(0.5) == 0.75 and events.devilChance == 0.5)
        assert(T.TriggerPlayerRevive(player) == true and events.preRevive == player and events.postRevive == player)

        -- Blue flies
        player:AddBlueFlies(3, player.Position, npc)
        assert(player:GetNumBlueFlies() == 3)

        -- Status helpers
        npc:AddFreeze(player, 30)
        npc:AddConfusion(player, 30, false)
        npc:AddSlowing(player, 30, 0.5, Color(1, 1, 1, 1))
        npc:AddBurn(player, 30, 2.0)
        npc:AddPoison(player, 30, 2.0)
        npc:AddFear(player, 30)
        npc:AddCharmed(player, 30)
        assert(npc:HasEntityFlags(EntityFlag.FLAG_FREEZE))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_CONFUSION))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_SLOW))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_BURN))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_POISON))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_FEAR))
        assert(npc:HasEntityFlags(EntityFlag.FLAG_CHARM))

        -- UsePill & UseCard cancel / pass-through
        local usePillCount, useCardCount = 0, 0
        mod:AddCallback(ModCallbacks.MC_PRE_USE_PILL, function(_, eff)
            if eff == PillEffect.PILLEFFECT_HEALTH_DOWN then return true end
        end)
        mod:AddCallback(ModCallbacks.MC_USE_PILL, function() usePillCount = usePillCount + 1 end)
        mod:AddCallback(ModCallbacks.MC_PRE_USE_CARD, function(_, card)
            if card == Card.CARD_TOWER then return true end
        end)
        mod:AddCallback(ModCallbacks.MC_USE_CARD, function() useCardCount = useCardCount + 1 end)

        assert(player:UsePill(PillEffect.PILLEFFECT_HEALTH_DOWN, 1, 0) == false and usePillCount == 0)
        assert(player:UsePill(PillEffect.PILLEFFECT_HEALTH_UP, 1, 0) == true and usePillCount == 1)
        assert(player:UseCard(Card.CARD_TOWER, 0) == false and useCardCount == 0)
        assert(player:UseCard(Card.CARD_HERMIT, 0) == true and useCardCount == 1)
    end,

    test_main_exposes_ctx_utils = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        package.loaded["main"] = nil
        package.loaded["scripts.core.utils"] = nil
        _G.ApexRelics = nil
        local Utils = require("scripts.core.utils")
        require("main")
        assert(ApexRelics.Ctx ~= nil and ApexRelics.Ctx.Utils == Utils, "Expected main.lua to expose ctx.Utils")
    end,

    test_resolve_owner_player_walks_tear_familiar_and_returns_nil_for_enemies = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local player = T.CreatePlayer(PlayerType.PLAYER_LILITH)
        local incubus = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 280), player)
        local tear = T.SpawnTear(incubus.Position, Vector(8, 0), incubus)
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 200), 20)
        local enemyProj = T.SpawnProjectile(enemy.Position, Vector(-4, 0), enemy)

        assert(Utils.ResolveOwnerPlayer(player) == player, "Direct player should resolve to self")
        assert(Utils.ResolveOwnerPlayer(incubus) == player, "Familiar should resolve to familiar.Player")
        assert(Utils.ResolveOwnerPlayer(tear) == player, "Tear spawned by Incubus should resolve to player")
        assert(Utils.ResolveOwnerPlayer(enemy) == nil, "Hostile enemy must resolve to nil")
        assert(Utils.ResolveOwnerPlayer(enemyProj) == nil, "Enemy projectile must resolve to nil")
        assert(Utils.ResolveOwnerPlayer(nil) == nil, "nil must resolve to nil")

        -- Depth cap guard (cyclic parent must not infinite-loop)
        local cycleA = {}
        local cycleB = { Parent = cycleA }
        cycleA.Parent = cycleB
        assert(Utils.ResolveOwnerPlayer(cycleA) == nil, "Cyclic parent chain must safely return nil")
    end,

    test_add_tear_flag_supports_method_and_plain_bitmask = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local tear = T.SpawnTear(player.Position, Vector(10, 0), player)
        assert(Utils.AddTearFlag(tear, TearFlags.TEAR_HOMING | TearFlags.TEAR_PIERCING) == true)
        assert(tear:HasTearFlags(TearFlags.TEAR_HOMING))
        assert(tear:HasTearFlags(TearFlags.TEAR_PIERCING))

        local plainTear = { TearFlags = TearFlags.TEAR_SPECTRAL }
        assert(Utils.AddTearFlag(plainTear, TearFlags.TEAR_MIDAS) == true)
        assert((plainTear.TearFlags & TearFlags.TEAR_SPECTRAL) == TearFlags.TEAR_SPECTRAL)
        assert((plainTear.TearFlags & TearFlags.TEAR_MIDAS) == TearFlags.TEAR_MIDAS)

        assert(Utils.AddTearFlag(nil, TearFlags.TEAR_HOMING) == false)
        assert(Utils.AddTearFlag(tear, nil) == false)
    end,

    test_phase2b_mock_enums_innate_continue_reset_and_familiar_multiplier = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

        assert(CollectibleType.COLLECTIBLE_DEEP_POCKETS == 416)
        assert(FamiliarVariant.INCUBUS == 80)
        assert(FamiliarVariant.WISP == 206)
        assert(FamiliarVariant.TWISTED_BABY == 235)
        assert(FamiliarVariant.ITEM_WISP == 237)
        assert(EffectVariant.BLACK_HOLE == 107)
        assert(EffectVariant.CRACK_THE_SKY == 19)
        assert(LaserVariant.LIGHT_BEAM == 5)
        assert(TearVariant.BONE == 29)
        assert(TearFlags.TEAR_LIGHT_FROM_HEAVEN ~= nil and TearFlags.TEAR_LIGHT_FROM_HEAVEN ~= 0)
        assert(TearFlags.TEAR_MIDAS ~= nil and TearFlags.TEAR_MIDAS ~= 0)
        assert(TearFlags.TEAR_RIFT ~= nil and TearFlags.TEAR_RIFT ~= 0)
        assert(SoundEffect.SOUND_BONE_SNAP == 462)
        assert(SoundEffect.SOUND_BLACK_POOF == 80)
        assert(SoundEffect.SOUND_LIGHTBOLT == 172)
        assert(SoundEffect.SOUND_PENNYPICKUP == 234)

        assert(ModCallbacks.MC_PRE_PLAYER_APPLY_INNATE_COLLECTIBLE_NUM == 1092)
        assert(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER == 1225)
        assert(ModCallbacks.MC_POST_FAMILIAR_FIRE_PROJECTILE == 1252)
        assert(ModCallbacks.MC_POST_FIRE_BONE_CLUB == 1254)
        assert(ModCallbacks.MC_PRE_PICKUP_VOIDED == 1265)
        assert(ModCallbacks.MC_PICKUP_GET_COIN_VALUE == 1250)
        assert(ModCallbacks.MC_POST_PICKUP_COLLISION == 1239)
        assert(ModCallbacks.MC_PRE_PLAYER_TRIGGER_ROOM_CLEAR == 1069)

        -- Deep Pockets via innate collectible raises GetMaxCoins() from 99 to 999 using real Compat helpers
        local Compat = loadFresh("scripts.core.compat")
        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER, { coins = 50 })
        assert(keeper.GetInnateCollectibleNum == nil, "Fictional GetInnateCollectibleNum must not exist on mock EntityPlayer")
        assert(keeper:GetMaxCoins() == 99)
        keeper:AddCoins(100)
        assert(keeper:GetNumCoins() == 99)

        Compat.AddInnateCollectible(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, 1, "apex_test")
        assert(Compat.GetInnateCollectibleCount(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_test") == 1)
        assert(keeper:HasCollectible(CollectibleType.COLLECTIBLE_DEEP_POCKETS) == true)
        assert(keeper:GetMaxCoins() == 999)
        keeper:AddCoins(500)
        assert(keeper:GetNumCoins() == 599)

        -- Safe remove revokes cleanly on both 1.0.12e and Rep+, and removing absent ID never corrupts count
        Compat.RemoveInnateCollectible(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, 1, "apex_test")
        assert(Compat.GetInnateCollectibleCount(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_test") == 0)
        Compat.RemoveInnateCollectible(keeper, CollectibleType.COLLECTIBLE_SAD_ONION, 1, "apex_test")
        keeper:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true)
        assert(keeper:GetCollectibleNum(CollectibleType.COLLECTIBLE_SAD_ONION) == 1,
            "Removing absent innate ID must never create negative spoof count on 1.0.12e")

        -- Simulated Save & Continue clears innate collectibles (mirroring rgon_changelog.txt)
        Compat.AddInnateCollectible(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, 1, "apex_test")
        assert(keeper:GetMaxCoins() == 999)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(Compat.GetInnateCollectibleCount(keeper, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_test") == 0)
        assert(keeper:GetMaxCoins() == 99)

        -- Familiar multiplier chains numeric return values across callbacks
        local mod = RegisterMod("Phase2BMockTest", 1)
        mod:AddCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, function(_, _fam, mult)
            return mult * 2.0
        end)
        mod:AddCallback(ModCallbacks.MC_EVALUATE_FAMILIAR_MULTIPLIER, function(_, _fam, mult)
            return mult * 1.35
        end)
        local fam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(300, 260), keeper)
        local chained = T.TriggerFamiliarMultiplier(fam)
        assert(approxEqual(chained, 2.7, 1e-4), "Expected chained multiplier 2.7, got " .. tostring(chained))
        fam:InvalidateCachedMultiplier()
        assert(approxEqual(fam:GetMultiplier(), 2.7, 1e-4))
    end,

    test_point_to_segment_distance = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        -- Point directly above midpoint of (0,0)-(100,0)
        assert(approxEqual(Utils.PointToSegmentDistance(Vector(50, 30), Vector(0, 0), Vector(100, 0)), 30.0, 1e-4))
        -- Point beyond endpoint clamps to endpoint
        assert(approxEqual(Utils.PointToSegmentDistance(Vector(130, 40), Vector(0, 0), Vector(100, 0)), 50.0, 1e-4))
        -- Degenerate zero-length segment
        assert(approxEqual(Utils.PointToSegmentDistance(Vector(3, 4), Vector(0, 0), Vector(0, 0)), 5.0, 1e-4))
        -- Nil safety
        assert(Utils.PointToSegmentDistance(nil, Vector(0, 0), Vector(10, 0)) == math.huge)
    end,

    test_phase3a_mock_enums_and_tainted_helpers = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

        -- Verified Phase 3A enums
        assert(EntityType.ENTITY_POOP == 245)
        assert(EntityPoopVariant.FLAMING == 13 and EntityPoopVariant.STINKY == 14 and EntityPoopVariant.HOLY == 16)
        assert(GridPoopVariant.RED == 1 and GridPoopVariant.HOLY == 6 and GridPoopVariant.BLACK == 5)
        assert(PoopSpellType.SPELL_BURNING == 3 and PoopSpellType.SPELL_STINKY == 5 and PoopSpellType.SPELL_HOLY == 7 and PoopSpellType.SPELL_LIQUID == 8 and PoopSpellType.SPELL_DIARRHEA == 11)
        assert(NullItemID.ID_BERSERK_SAMSON == 103 and NullItemID.ID_DARK_ARTS == 111 and NullItemID.ID_HEMOPTYSIS == 117)
        assert(CollectibleType.COLLECTIBLE_BERSERK == 704 and CollectibleType.COLLECTIBLE_HEMOPTYSIS == 726)
        assert(KnifeVariant.DONKEY_JAWBONE == 3 and KnifeVariant.BERSERK_CLUB == 3)
        assert(DamageFlag.DAMAGE_SPAWN_TEMP_HEART == (1 << 29))
        assert(EntityFlag.FLAG_BRIMSTONE_MARKED ~= nil and EntityFlag.FLAG_BRIMSTONE_MARKED ~= 0)
        assert(TearFlags.TEAR_BACKSTAB ~= nil and TearFlags.TEAR_BACKSTAB ~= 0)
        assert(EffectVariant.CREEP_LIQUID_POOP == 195 and EffectVariant.HALLOWED_GROUND == 112 and EffectVariant.SMOKE_CLOUD == 141 and EffectVariant.FART == 34)
        assert(SoundEffect.SOUND_SWORD_SPIN == 538 and SoundEffect.SOUND_LAZARUS_FLIP_DEAD == 582 and SoundEffect.SOUND_BERSERK_START == 592)
        assert(ModCallbacks.MC_POST_LASER_INIT == 47 and ModCallbacks.MC_POST_LASER_UPDATE == 48 and ModCallbacks.MC_POST_PLAYER_COLLISION == 1231)

        -- Player null effects, poop mana/spells, aim direction, flipped form
        local p = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B)
        assert(p:GetEffects():HasNullEffect(NullItemID.ID_DARK_ARTS) == false)
        p:GetEffects():AddNullEffect(NullItemID.ID_DARK_ARTS, false, 1)
        assert(p:GetEffects():HasNullEffect(NullItemID.ID_DARK_ARTS) == true)
        p:GetEffects():RemoveNullEffect(NullItemID.ID_DARK_ARTS, 1)
        assert(p:GetEffects():HasNullEffect(NullItemID.ID_DARK_ARTS) == false)

        p:AddPoopMana(3)
        assert(p:GetPoopMana() == 3)
        p:SetPoopSpell(0, PoopSpellType.SPELL_BURNING)
        assert(p:GetPoopSpell(0) == PoopSpellType.SPELL_BURNING)
        assert(p:GetAimDirection() ~= nil)

        local lazA = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B)
        local lazB = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B)
        lazA:SetFlippedForm(lazB)
        assert(lazA:GetFlippedForm() == lazB and lazB:GetFlippedForm() == lazA)

        -- SpawnEffect, SpawnEntityPoop, TriggerPlayerCollision, TriggerFamiliarCollision/Update
        local mod = RegisterMod("Phase3AMockTest", 1)
        local seen = {}
        mod:AddCallback(ModCallbacks.MC_POST_EFFECT_INIT, function(_, eff) seen.eff = eff end)
        mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, function(_, pl, col) seen.pcol = { pl, col } end)
        mod:AddCallback(ModCallbacks.MC_PRE_FAMILIAR_COLLISION, function(_, fam, col) seen.fcol = { fam, col }; return true end)
        mod:AddCallback(ModCallbacks.MC_FAMILIAR_UPDATE, function(_, fam) seen.fupd = fam end)

        local eff = T.SpawnEffect(EffectVariant.CREEP_LIQUID_POOP, Vector(300, 260), p)
        assert(eff ~= nil and eff:Exists() and seen.eff == eff)
        local ePoop = T.SpawnEntityPoop(EntityPoopVariant.FLAMING, Vector(310, 260), p)
        assert(ePoop ~= nil and ePoop.Type == EntityType.ENTITY_POOP and ePoop.Variant == EntityPoopVariant.FLAMING)
        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320, 260), 20)
        T.TriggerPlayerCollision(p, enemy, false)
        assert(seen.pcol[1] == p and seen.pcol[2] == enemy)
        local clot = T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(300, 280), p)
        T.TriggerFamiliarUpdate(clot)
        assert(seen.fupd == clot)
        local proj = T.SpawnProjectile(Vector(300, 280), Vector(1, 0), enemy)
        assert(T.TriggerFamiliarCollision(clot, proj, false) == true and seen.fcol[1] == clot)
        assert(p.GetMaxCharge == nil and type(p.GetActiveMaxCharge) == "function",
            "Mock must expose real REPENTOGON GetActiveMaxCharge, not fictional GetMaxCharge")
    end,

    test_make_entity_ref_supports_luabridge_callable_table = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        -- Real Isaac LuaBridge exposes EntityRef as a callable table (NOT type == "function")!
        assert(type(_G.EntityRef) == "table", "Mock EntityRef must be a LuaBridge-faithful callable table")
        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local ref = Utils.MakeEntityRef(player)
        assert(ref ~= nil and ref.Entity == player and ref._isEntityRef == true,
            "Utils.MakeEntityRef must invoke LuaBridge callable-table EntityRef(entity)")

        -- Safe fallback when EntityRef global is absent
        local savedCtor = _G.EntityRef
        _G.EntityRef = nil
        local fallbackRef = Utils.MakeEntityRef(player)
        _G.EntityRef = savedCtor
        assert(fallbackRef ~= nil and fallbackRef.Entity == player)
    end,

    test_phase3b_mock_enums_history_and_triggers = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

        -- Verified Phase 3B enums
        assert(EntityType.ENTITY_DARK_ESAU == 866)
        assert(EffectVariant.ANIMA_CHAIN == 193)
        assert(EffectVariant.RED_CANDLE_FLAME == 52)
        assert(EffectVariant.HOT_BOMB_FIRE == 51)
        assert(EffectVariant.ROCK_EXPLOSION == 62)
        assert(EntityFlag.FLAG_GLITCH ~= nil and EntityFlag.FLAG_GLITCH ~= 0)
        assert(EntityFlag.FLAG_ICE ~= nil and EntityFlag.FLAG_ICE ~= 0)
        assert(EntityFlag.FLAG_HELD ~= nil and EntityFlag.FLAG_HELD ~= 0)
        assert(EntityFlag.FLAG_THROWN ~= nil and EntityFlag.FLAG_THROWN ~= 0)
        assert(SoundEffect.SOUND_EDEN_GLITCH == 595 and SoundEffect.SOUND_STATIC == 81)
        assert(SoundEffect.SOUND_WHIP == 494 and SoundEffect.SOUND_WHIP_HIT == 495)
        assert(SoundEffect.SOUND_CASH_REGISTER == 274 and SoundEffect.SOUND_ROCK_CRUMBLE == 137)
        assert(SoundEffect.SOUND_BONE_BOUNCE == 499 and SoundEffect.SOUND_ANIMA_TRAP == 611)
        assert(SoundEffect.SOUND_ANIMA_BREAK == 613 and SoundEffect.SOUND_DARK_ESAU_OPEN == 616)

        -- Verified Phase 3B callbacks (present on both 1.0.12e and Rep+)
        assert(ModCallbacks.MC_PRE_ENTITY_THROW == 1040)
        assert(ModCallbacks.MC_POST_ENTITY_THROW == 1041)
        assert(ModCallbacks.MC_PLAYER_GRID_COLLISION == 1172)
        assert(ModCallbacks.MC_POST_NPC_COLLISION == 1247)
        assert(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS == 1266)

        -- Player History API + HeldEntity + AddItemWisp
        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN_B)
        eden:AddCollectible(CollectibleType.COLLECTIBLE_SAD_ONION, 0, true, ItemPoolType.POOL_TREASURE)
        local hist = eden:GetHistory()
        assert(hist ~= nil and type(hist.GetCollectiblesHistory) == "function")
        local items = hist:GetCollectiblesHistory()
        assert(#items == 1)
        assert(items[1]:GetItemID() == CollectibleType.COLLECTIBLE_SAD_ONION)
        assert(items[1]:GetItemPoolType() == ItemPoolType.POOL_TREASURE)
        assert(items[1]:IsTrinket() == false)

        local beth = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B)
        local itemWisp = beth:AddItemWisp(CollectibleType.COLLECTIBLE_SPOON_BENDER, beth.Position)
        assert(itemWisp ~= nil and itemWisp.Variant == FamiliarVariant.ITEM_WISP and itemWisp.SubType == CollectibleType.COLLECTIBLE_SPOON_BENDER)

        -- Isaac.Spawn(ENTITY_FAMILIAR) creates real EntityFamiliar with ToFamiliar()
        local locust = Isaac.Spawn(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST, 0, beth.Position, Vector(0, 0), beth)
        assert(locust ~= nil and type(locust.ToFamiliar) == "function" and locust:ToFamiliar() == locust)

        -- Pickup:IsShopItem()
        local priced = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 260), { price = 15 })
        local freePickup = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, Vector(310, 260))
        assert(priced:IsShopItem() == true and freePickup:IsShopItem() == false)

        -- Entity throw, Abyss void, Dark Esau NPC collision, and Player grid collision triggers
        local mod = RegisterMod("Phase3BMockTest", 1)
        local events = {}
        mod:AddCallback(ModCallbacks.MC_PRE_ENTITY_THROW, function(_, pl, held, vel)
            events.preThrow = { pl, held, vel }
            return vel * 2.0
        end)
        mod:AddCallback(ModCallbacks.MC_POST_ENTITY_THROW, function(_, pl, held, vel)
            events.postThrow = { pl, held, vel }
        end)
        mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_VOIDED_ABYSS, function(_, pk)
            events.abyss = pk
        end)
        mod:AddCallback(ModCallbacks.MC_PRE_NPC_COLLISION, function(_, npc, col)
            events.preNpcCol = { npc, col }
            return true
        end, EntityType.ENTITY_DARK_ESAU)
        mod:AddCallback(ModCallbacks.MC_POST_NPC_COLLISION, function(_, npc, col)
            events.postNpcCol = { npc, col }
        end, EntityType.ENTITY_DARK_ESAU)
        mod:AddCallback(ModCallbacks.MC_PLAYER_GRID_COLLISION, function(_, pl, idx, grid)
            events.gridCol = { pl, idx, grid }
        end)

        local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL_B)
        local body = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN_B)
        soul:SetOtherTwin(body)
        body:SetOtherTwin(soul)
        soul:SetHeldEntity(body)
        assert(soul:GetHeldEntity() == body)
        local finalVel = T.TriggerEntityThrow(soul, body, Vector(10, 0))
        assert(finalVel.X == 20 and events.postThrow[3].X == 20)
        assert(body:HasEntityFlags(EntityFlag.FLAG_THROWN) == true)

        T.TriggerPickupVoidedAbyss(priced)
        assert(events.abyss == priced)

        local esau = T.SpawnDarkEsau(Vector(250, 250))
        assert(esau ~= nil and esau.Type == EntityType.ENTITY_DARK_ESAU)
        local npcColRes = T.TriggerNpcCollision(esau, eden, false)
        assert(npcColRes == true and events.preNpcCol[1] == esau and events.postNpcCol == nil)

        local rock = T.SetGridEntity(Vector(200, 200), GridEntityType.GRID_ROCK)
        T.TriggerPlayerGridCollision(body, rock:GetGridIndex(), rock)
        assert(events.gridCol[1] == body and events.gridCol[3] == rock)
    end,

    test_resolve_owner_player_casts_base_entity_via_to_familiar_when_spawner_nil = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Utils = loadFresh("scripts.core.utils")

        local owner = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B)
        -- Real Isaac FindByType / MC_POST_ENTITY_REMOVE passes base Entity userdata:
        -- no .Player field and SpawnerEntity == nil after room transition/Continue, only :ToFamiliar().Player exists!
        local baseFamiliarEntity = {
            Type = EntityType.ENTITY_FAMILIAR,
            Variant = FamiliarVariant.ITEM_WISP,
            SpawnerEntity = nil,
            Parent = nil,
            ToFamiliar = function()
                return { Player = owner }
            end,
        }
        assert(Utils.ResolveOwnerPlayer(baseFamiliarEntity) == owner,
            "Utils.ResolveOwnerPlayer must call :ToFamiliar() to resolve .Player on base Entity userdata")
    end,
}
