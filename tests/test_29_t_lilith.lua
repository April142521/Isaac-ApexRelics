local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.29_t_lilith"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local UmbilicalScourge = require("scripts.items.tainted.29_t_lilith")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTLilith", 1)
    SaveManager.Init(mod)
    UmbilicalScourge.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, UmbilicalScourge
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-3)
end

return {
    test_non_holder_ignored = function()
        local _, _, _, SaveManager = setup()
        local p = T.CreatePlayer(PlayerType.PLAYER_LILITH_B)
        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(340, 280), p)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 280), 100)
        local proj = T.SpawnProjectile(Vector(360, 280), Vector(-2, 0), foe)

        foe:TakeDamage(10, 0, EntityRef(gello), 0)
        assert(approxEqual(foe._lastDamageAmount, 10, 1e-3), "Non-holder whip damage must remain unchanged")
        assert(proj:Exists(), "Non-holder must not clear projectiles")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_lilith == nil)
    end,

    test_gello_whip_stacks_rhythm_scales_damage_reach_clears_bullets_and_ignores_tears = function()
        local _, _, Registry, _, _, Scourge = setup()
        local def = Registry.GetByKey("t_lilith")
        local p = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { damage = 5.0, tearRange = 260 })
        p:AddCollectible(def.itemId, 0, true)

        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(360, 280), p, { velocity = Vector(10, 0) })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(380, 280), 500)

        -- Gello's TEAR hit must NOT count as a whip hit
        local gelloTear = T.SpawnTear(Vector(370, 280), Vector(8, 0), gello)
        foe:TakeDamage(5, 0, EntityRef(gelloTear), 0)
        assert(Scourge.GetWhipRhythm(p) == 0, "Gello tear hit must NOT increment Whip Rhythm")

        -- 1st whip strike
        local proj = T.SpawnProjectile(Vector(395, 280), Vector(-2, 0), foe)
        foe:TakeDamage(10, 0, EntityRef(gello), 0)
        -- Same-frame collision callback must NOT double-count the same strike
        T.TriggerFamiliarCollision(gello, foe, false)
        assert(Scourge.GetWhipRhythm(p) == 1, "Expected Whip Rhythm == 1 without double-count, got " .. tostring(Scourge.GetWhipRhythm(p)))
        assert(approxEqual(foe._lastDamageAmount, 11.0, 1e-2), "Expected 1.1x damage at 1 stack, got " .. tostring(foe._lastDamageAmount))
        assert(not proj:Exists() and proj._dieCalls == 0, "Whip hit must clear nearby enemy projectiles via Remove()")

        -- Strikes 2, 3, 4 on distinct frames
        for expected = 2, 4 do
            T.AdvanceFrames(12)
            foe:TakeDamage(10, 0, EntityRef(gello), 0)
            assert(Scourge.GetWhipRhythm(p) == expected, "Expected rhythm " .. expected)
            assert(approxEqual(foe._lastDamageAmount, 10 * (1.0 + expected * 0.10), 1e-2))
        end

        -- Range cache increases with rhythm stacks
        p.TearRange = 260
        p:AddCacheFlags(CacheFlag.CACHE_RANGE)
        p:EvaluateItems()
        assert(p.TearRange > 260, "Expected Whip Rhythm to extend tear/whip range")

        -- Outward whip launch gets capped reach velocity boost
        T.AdvanceFrames(12)
        gello.Position = Vector(340, 280)
        gello.Velocity = Vector(10, 0) -- moving away from player at (320, 280)
        T.TriggerFamiliarUpdate(gello)
        assert(gello.Velocity.X > 10.5 and gello.Velocity.X <= 22.0,
            "Expected boosted capped outward whip velocity, got " .. tostring(gello.Velocity.X))

        -- Idle decay resets rhythm after 180+ frames without hits
        T.AdvanceFrames(190)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(Scourge.GetWhipRhythm(p) == 0, "Expected Whip Rhythm to expire after decay window")
    end,

    test_fifth_hit_twin_whip_cross_slash_2_5x_crit_and_clamped_pull = function()
        local _, _, Registry, _, _, Scourge = setup()
        local def = Registry.GetByKey("t_lilith")
        local p = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { damage = 10.0 })
        p:AddCollectible(def.itemId, 0, true)

        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(320, 260), p)
        local primary = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320, 260), 500)
        local nearby = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200) -- 80px away
        local wallFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(70, 260), 200) -- near left wall (TopLeft X=60)
        local farFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(550, 400), 200) -- outside 130px

        -- Hits 1..4
        for _ = 1, 4 do
            T.AdvanceFrames(12)
            primary:TakeDamage(10, 0, EntityRef(gello), 0)
        end

        local nearbyHpBefore = nearby.HitPoints
        local nearbyPosBefore = nearby.Position.X
        local farHpBefore = farFoe.HitPoints
        local projAt100 = T.SpawnProjectile(Vector(420, 260), Vector(-2, 0), primary)

        -- 5th hit triggers Twin-Whip Cross Slash!
        T.AdvanceFrames(12)
        primary:TakeDamage(10, 0, EntityRef(gello), 0)

        assert(approxEqual(primary._lastDamageAmount, 25.0, 1e-2),
            "5th hit must deal 2.5x crit damage to primary target, got " .. tostring(primary._lastDamageAmount))
        assert(nearby.HitPoints < nearbyHpBefore, "Twin-Whip Cross Slash must damage nearby enemies in 110px AoE")
        assert(approxEqual(nearbyHpBefore - nearby.HitPoints, 25.0, 1e-2),
            "Nearby enemy must take single controlled 2.5x AoE hit (no recursion), lost " .. tostring(nearbyHpBefore - nearby.HitPoints))
        assert(nearby.Position.X < nearbyPosBefore, "Nearby enemy must be gently pulled toward impact")
        assert(farFoe.HitPoints == farHpBefore, "Far enemy outside AoE must not be hit")
        assert(not projAt100:Exists(), "Twin-Whip Cross Slash must clear projectiles within 110px")

        -- Verify twin visual CLEAVER_SLASH effects with CollisionDamage == 0
        local slashes = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.CLEAVER_SLASH)
        assert(#slashes >= 2, "Expected twin crossed CLEAVER_SLASH visuals, got " .. tostring(#slashes))
        for _, s in ipairs(slashes) do
            assert((s.CollisionDamage or 0) == 0, "Visual slash effects must have CollisionDamage == 0")
        end

        -- Verify pull clamp near wall (secondary foe at X=90 pulled toward wall anchor at X=64 stays clamped >= 84)
        local wallAnchor = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(64, 260), 500)
        wallFoe.Position = Vector(90, 260)
        local gelloWall = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(64, 260), p)
        for _ = 1, 5 do
            T.AdvanceFrames(12)
            wallAnchor:TakeDamage(10, 0, EntityRef(gelloWall), 0)
        end
        assert(wallFoe.Position.X >= 60 + 24 - 0.1, "Pulled enemy must stay clamped inside safe room interior bounds, got X=" .. tostring(wallFoe.Position.X))
    end,

    test_coop_isolation_and_reinit_cleanup = function()
        local mod, Compat, Registry, SaveManager, Utils, Scourge = setup()
        local def = Registry.GetByKey("t_lilith")
        local p1 = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { controllerIndex = 0 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { controllerIndex = 1 })
        p1:AddCollectible(def.itemId, 0, true)

        local gello2 = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(300, 260), p2)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(310, 260), 100)
        foe:TakeDamage(10, 0, EntityRef(gello2), 0)
        assert(Scourge.GetWhipRhythm(p1) == 0, "P2's Gello must not stack P1's Whip Rhythm")

        Scourge.Init(mod, {
            Compat = Compat,
            Registry = Registry,
            SaveManager = SaveManager,
            Utils = Utils,
        })
        assert(Scourge.Key == "t_lilith")
    end,

    test_real_engine_player_source_whip_idle_gello_ignored_and_pit_safe_pull = function()
        local _, _, Registry, _, _, Scourge = setup()
        local def = Registry.GetByKey("t_lilith")
        local p = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { position = Vector(260, 280), damage = 10.0 })
        p:AddCollectible(def.itemId, 0, true)

        -- Idle Gello sitting at rest (Velocity = 0) touching an enemy must NOT trigger whip stacks or damage!
        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(260, 280), p, { velocity = Vector(0, 0) })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 280), 300)
        T.TriggerFamiliarCollision(gello, foe, false)
        assert(Scourge.GetWhipRhythm(p) == 0, "Idle Gello collision must NOT stack Whip Rhythm")
        assert(foe.HitPoints == 300, "Idle Gello collision must NOT deal synthetic whip damage")

        -- Real Isaac Entity_Familiar::ai_umbilical_baby passes Source.Entity = EntityPlayer (and ExtraSource = Gello on Rep+)!
        gello.Position = Vector(322, 280)
        gello.Velocity = Vector(12, 0) -- actively whipping outward
        T.TriggerFamiliarUpdate(gello)
        T.AdvanceFrames(1)
        foe:TakeDamage(10, 0, EntityRef(p), 0, EntityRef(gello))
        assert(Scourge.GetWhipRhythm(p) == 1,
            "Real-engine Gello whip (Source=player, ExtraSource=gello on Rep+ / active whip on 1.0.12e) must stack Whip Rhythm, got " .. tostring(Scourge.GetWhipRhythm(p)))
        assert(approxEqual(foe._lastDamageAmount, 11.0, 1e-2),
            "Real-engine Gello whip must scale damage via { Damage = ... } to 11.0, got " .. tostring(foe._lastDamageAmount))

        -- Pit-safe pull: grounded enemy next to a pit between it and impact must NOT be pulled onto the pit tile!
        local pitTilePos = Vector(360, 280)
        T.SetGridEntity(pitTilePos, GridEntityType.GRID_PIT)
        local grounded = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(382, 280), 300)
        for _ = 2, 5 do
            T.AdvanceFrames(12)
            gello.Position = Vector(322, 280)
            gello.Velocity = Vector(12, 0)
            T.TriggerFamiliarUpdate(gello)
            foe:TakeDamage(10, 0, EntityRef(p), 0, EntityRef(gello))
        end
        local colAtDest = Game():GetRoom():GetGridCollisionAtPos(grounded.Position)
        assert(colAtDest == GridCollisionClass.COLLISION_NONE,
            "Twin-Whip pull must NEVER shove a grounded enemy onto a pit/rock tile, got collision=" .. tostring(colAtDest))
    end,

    test_fifth_hit_collision_before_take_dmg_cancels_redundant_vanilla_hit = function()
        local _, _, Registry = setup()
        local def = Registry.GetByKey("t_lilith")
        local p = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { position = Vector(260, 280), damage = 10.0 })
        p:AddCollectible(def.itemId, 0, true)

        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(315, 280), p, { velocity = Vector(12, 0) })
        local primary = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 280), 1000)

        -- Hits 1..4 via normal TakeDamage
        for _ = 1, 4 do
            T.AdvanceFrames(12)
            gello.Velocity = Vector(12, 0)
            T.TriggerFamiliarUpdate(gello)
            primary:TakeDamage(20, 0, EntityRef(p), 0, EntityRef(gello))
        end

        -- Hit #5 (same frame): MC_POST_FAMILIAR_COLLISION fires BEFORE MC_ENTITY_TAKE_DMG!
        T.AdvanceFrames(12)
        gello.Velocity = Vector(12, 0)
        T.TriggerFamiliarUpdate(gello)
        local hpBefore5 = primary.HitPoints
        T.TriggerFamiliarCollision(gello, primary, false) -- synthetic 2.5 * 20 = 50 damage
        primary:TakeDamage(20, 0, EntityRef(p), 0, EntityRef(gello)) -- redundant vanilla 1.0x hit -> MUST be cancelled!
        local dealt5 = hpBefore5 - primary.HitPoints
        assert(approxEqual(dealt5, 50.0, 1e-2),
            "5th hit (collision before same-frame TakeDamage) must deal strictly 2.5x (50), not 3.5x (70), got " .. tostring(dealt5))

        -- Hits 6..9
        for _ = 6, 9 do
            T.AdvanceFrames(12)
            gello.Velocity = Vector(12, 0)
            T.TriggerFamiliarUpdate(gello)
            primary:TakeDamage(20, 0, EntityRef(p), 0, EntityRef(gello))
        end

        -- Hit #10 (now+1): MC_POST_FAMILIAR_COLLISION fires 1 frame BEFORE MC_ENTITY_TAKE_DMG!
        T.AdvanceFrames(12)
        gello.Velocity = Vector(12, 0)
        T.TriggerFamiliarUpdate(gello)
        local hpBefore10 = primary.HitPoints
        T.TriggerFamiliarCollision(gello, primary, false) -- synthetic 2.5 * 20 = 50 damage
        T.AdvanceFrames(1)
        primary:TakeDamage(20, 0, EntityRef(p), 0, EntityRef(gello)) -- redundant vanilla 1.0x hit at now+1 -> MUST be cancelled!
        local dealt10 = hpBefore10 - primary.HitPoints
        assert(approxEqual(dealt10, 50.0, 1e-2),
            "10th hit (collision before next-frame TakeDamage) must deal strictly 2.5x (50), not 3.5x (70), got " .. tostring(dealt10))
    end,
}
