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
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_FLIP, {
        Name = "Flip",
        Type = ItemType.ITEM_ACTIVE,
        MaxCharges = 6,
    })
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    local SaveManager = loadFresh("scripts.core.save_manager")
    local Utils = loadFresh("scripts.core.utils")
    local Hourglass = loadFresh("scripts.items.tainted.26_t_lazarus")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTLazarus", 1)
    SaveManager.Init(mod)
    Hourglass.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Hourglass, Registry, SaveManager, Compat, mod
end

return {
    test_pickup_mirrors_to_flipped_form_without_recursion = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, { controllerIndex = 0 })
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, { controllerIndex = 0 })
        lazAlive:SetFlippedForm(lazDead)

        lazAlive:AddCollectible(def.itemId, 0, true)
        assert(lazAlive:GetCollectibleNum(def.itemId) == 1)
        assert(lazDead:GetCollectibleNum(def.itemId) == 1, "Relic must mirror once to flipped form")
    end,

    test_35_percent_inactive_form_projection_without_cache_ping_pong = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            damage = 4.0,
            maxFireDelay = 10,
        })
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, {
            controllerIndex = 0,
            damage = 10.0,
            maxFireDelay = 4, -- TPS = 6.0
        })
        lazAlive:SetFlippedForm(lazDead)
        lazAlive:AddCollectible(def.itemId, 0, true)

        -- Capture raw stats cleanly on lazDead, then evaluate lazAlive
        lazDead.Damage = 10.0
        lazDead.MaxFireDelay = 4
        lazDead:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        lazDead:EvaluateItems()

        lazAlive.Damage = 4.0
        lazAlive.MaxFireDelay = 10
        lazAlive:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        lazAlive:EvaluateItems()
        -- Alive receives 4.0 + 35% of Dead's raw 10.0 = 7.5
        assert(approxEqual(lazAlive.Damage, 7.5, 1e-3),
            "Expected Alive projected damage 7.5, got " .. tostring(lazAlive.Damage))
        local aliveTps = 30.0 / (lazAlive.MaxFireDelay + 1.0)
        local expectedAliveTps = (30.0 / 11.0) + 6.0 * 0.35
        assert(approxEqual(aliveTps, expectedAliveTps, 1e-2),
            "Expected Alive projected TPS " .. expectedAliveTps .. ", got " .. tostring(aliveTps))

        -- Now re-evaluate Dead: must project 35% of Alive's RAW 4.0 (1.4), NOT inflated 7.5!
        lazDead.Damage = 10.0
        lazDead.MaxFireDelay = 4
        lazDead:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        lazDead:EvaluateItems()
        assert(approxEqual(lazDead.Damage, 11.4, 1e-3),
            "Expected Dead projected damage 11.4 (no ping-pong), got " .. tostring(lazDead.Damage))

        -- Steady-state ticks must NOT cause 60-FPS cache re-evaluation loops
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazAlive)
        local evalCount = 0
        local origEval = lazAlive.EvaluateItems
        lazAlive.EvaluateItems = function(self, ...)
            evalCount = evalCount + 1
            return origEval(self, ...)
        end
        for _ = 1, 10 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazAlive)
        end
        assert(evalCount == 0, "Steady-state ticks must trigger 0 EvaluateItems calls, got " .. evalCount)
    end,

    test_flip_grants_2s_invincibility_room_slow_and_6s_inherited_tear_effects = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            position = Vector(200, 260),
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        lazAlive.TearFlags = TearFlags.TEAR_HOMING | TearFlags.TEAR_POISON
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, {
            controllerIndex = 0,
            position = Vector(200, 260),
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        lazAlive:SetFlippedForm(lazDead)
        lazAlive:AddCollectible(def.itemId, 0, true)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 50)
        local nearProj = T.SpawnProjectile(Vector(250, 260), Vector(-2, 0), foe)

        lazAlive:UseActiveItem(CollectibleType.COLLECTIBLE_FLIP, 0, ActiveSlot.SLOT_POCKET)

        assert(lazDead:GetDamageCooldown() >= 60, "Flip must grant >= 60f (2s) invincibility to new form")
        assert(foe:HasEntityFlags(EntityFlag.FLAG_SLOW), "Flip must apply room-wide slow to enemies")
        assert(not nearProj:Exists() and nearProj._dieCalls == 0, "Flip must clear nearby shots via Remove()")

        -- Within 180f (6s), new form's tears inherit previous form's TearFlags
        local tear1 = T.SpawnTear(lazDead.Position, Vector(10, 0), lazDead)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear1)
        assert(tear1:HasTearFlags(TearFlags.TEAR_HOMING) and tear1:HasTearFlags(TearFlags.TEAR_POISON),
            "Tears during 6s Flip window must inherit previous form TearFlags")

        -- Past 180f, inheritance expires
        T.AdvanceFrames(185)
        local tear2 = T.SpawnTear(lazDead.Position, Vector(10, 0), lazDead)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear2)
        assert(not tear2:HasTearFlags(TearFlags.TEAR_HOMING) and not tear2:HasTearFlags(TearFlags.TEAR_POISON),
            "Tear inheritance must expire after 180f (6s)")
    end,

    test_strong_enemy_and_boss_kills_accelerate_flip_charge_in_pocket_slot = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local laz = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        laz:AddCollectible(def.itemId, 0, true)

        local weak = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 260), 20, { maxHp = 20 })
        weak:Kill()
        assert(laz:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 0, "Weak enemy kill must not add Flip charge")

        local strong = T.AddEnemy(EntityType.ENTITY_CLOTTY, 0, Vector(280, 260), 50, { maxHp = 50 })
        strong:Kill()
        assert(laz:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 1, "Strong enemy kill must add +1 Flip charge")

        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(300, 260), 200, { isBoss = true, maxHp = 200 })
        boss:Kill()
        assert(laz:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 3, "Boss kill must add +2 Flip charge (1 -> 3)")

        -- Never overcharges above MaxCharges = 6
        laz:SetActiveCharge(5, ActiveSlot.SLOT_POCKET)
        local boss2 = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(320, 260), 200, { isBoss = true, maxHp = 200 })
        boss2:Kill()
        assert(laz:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 6, "Flip charge must cap strictly at 6")
    end,

    test_warm_continue_and_json_safe_persistence_without_userdata = function()
        local _Hourglass, Registry, SaveManager, Compat, mod = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            damage = 4.0,
            maxFireDelay = 10,
        })
        lazAlive.TearFlags = TearFlags.TEAR_HOMING
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, {
            controllerIndex = 0,
            damage = 12.0,
            maxFireDelay = 5,
        })
        lazAlive:SetFlippedForm(lazDead)
        lazAlive:AddCollectible(def.itemId, 0, true)

        -- Evaluate both so snapshots persist
        lazDead:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        lazDead:EvaluateItems()
        lazAlive:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        lazAlive:EvaluateItems()

        -- Save via MC_PRE_GAME_EXIT -> verify pure JSON serialization (no userdata/BitSet128)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedStr = Isaac.LoadModData(mod)
        assert(type(savedStr) == "string" and #savedStr > 0)
        local decoded = Compat.DecodeJSON(savedStr)
        assert(type(decoded) == "table" and type(decoded.run) == "table")

        -- Warm Continue with only lazAlive spawned (GetFlippedForm() == nil): must project from persisted dead snapshot!
        lazAlive._flippedForm = nil
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazAlive)

        lazAlive.Damage = 4.0
        lazAlive:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        lazAlive:EvaluateItems()
        assert(approxEqual(lazAlive.Damage, 4.0 + 12.0 * 0.35, 1e-3),
            "Warm Continue must project 35% of persisted inactive form damage (8.2), got " .. tostring(lazAlive.Damage))

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, { controllerIndex = 1 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, nonHolder)
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_lazarus == nil)
    end,

    test_continue_with_live_flipped_form_does_not_compound_projected_stats_and_ignores_room_clear_autoflip = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            damage = 4.0,
            maxFireDelay = 10,
        })
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, {
            controllerIndex = 0,
            damage = 10.0,
            maxFireDelay = 5,
        })
        lazAlive:SetFlippedForm(lazDead)
        lazAlive:AddCollectible(def.itemId, 0, true)

        -- Evaluate both forms so raw snapshots (4.0 & 10.0) persist and lazDead.Damage becomes projected 11.4
        lazDead.Damage = 10.0
        lazDead:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        lazDead:EvaluateItems()
        lazAlive.Damage = 4.0
        lazAlive:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        lazAlive:EvaluateItems()
        lazDead.Damage = 10.0
        lazDead:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        lazDead:EvaluateItems()
        assert(approxEqual(lazDead.Damage, 11.4, 1e-3))

        -- Save & Continue with REAL non-nil GetFlippedForm() where lazDead.Damage is STILL 11.4 (inflated!)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazAlive)

        lazAlive.Damage = 4.0
        lazAlive:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        lazAlive:EvaluateItems()
        -- Must project 35% of persisted raw 10.0 (== 7.5), NEVER 35% of inflated 11.4 (== 7.99)!
        assert(approxEqual(lazAlive.Damage, 7.5, 1e-3),
            "Continue with live GetFlippedForm must read persisted raw 10.0 (7.5), NOT compound inflated 11.4, got " .. tostring(lazAlive.Damage))

        -- Vanilla room-clear auto-flip (form switches WITHOUT MC_USE_ITEM(FLIP)) must NOT trigger active-Flip burst!
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 50)
        lazDead._invulnFrames = 0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazAlive)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, lazDead) -- form swapped without active Flip
        assert(lazDead:GetDamageCooldown() == 0 and not foe:HasEntityFlags(EntityFlag.FLAG_SLOW),
            "Vanilla room-clear auto-flip must NOT fire active Flip invincibility/slow burst")
    end,

    test_flip_clones_mutable_bitset128_by_value_and_passes_real_entity_ref = function()
        local _Hourglass, Registry = setupModule()
        local def = Registry.GetByKey("t_lazarus")

        assert(type(_G.BitSet128) == "table", "Mock BitSet128 must be a LuaBridge-faithful callable table")
        local mutableFlags = BitSet128(TearFlags.TEAR_HOMING, 0)
        local lazAlive = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            position = Vector(200, 260),
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        lazAlive.TearFlags = mutableFlags
        local lazDead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, {
            controllerIndex = 0,
            position = Vector(200, 260),
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 0 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        lazAlive:SetFlippedForm(lazDead)
        lazAlive:AddCollectible(def.itemId, 0, true)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 50)
        lazAlive:UseActiveItem(CollectibleType.COLLECTIBLE_FLIP, 0, ActiveSlot.SLOT_POCKET)

        -- Verify slow source passed a real EntityRef
        assert(foe._statusEffects ~= nil and foe._statusEffects.slow ~= nil and foe._statusEffects.slow.source ~= nil
            and foe._statusEffects.slow.source._isEntityRef == true,
            "Flip AddSlowing must pass a real EntityRef")

        -- Mutate original BitSet128 in-place (simulating Isaac reusing/mutating player.TearFlags userdata)
        mutableFlags.l = 0
        mutableFlags.h = 0

        local tear = T.SpawnTear(lazDead.Position, Vector(10, 0), lazDead)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        assert(tear:HasTearFlags(TearFlags.TEAR_HOMING),
            "Flip must value-clone BitSet128 via callable-table BitSet128(l, h) so later mutation cannot wipe inherited flags")
    end,
}
