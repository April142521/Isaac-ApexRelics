local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.33_t_bethany"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local Seal = require("scripts.items.tainted.33_t_bethany")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTBethany", 1)
    SaveManager.Init(mod)
    Seal.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, Seal
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-2)
end

return {
    test_non_holder_ignored_and_no_save_bloat = function()
        local _, _, _, SaveManager = setup()
        local p = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B)
        local wisp = p:AddItemWisp(CollectibleType.COLLECTIBLE_SPOON_BENDER, p.Position)
        wisp.HitPoints = 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(wisp.HitPoints == 1, "Non-holder item wisp must not heal on new room")
        wisp:TakeDamage(2, 0, nil, 0)
        assert(wisp.HitPoints == 0, "Non-holder item wisp must not have shimmer ward")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_bethany == nil)
    end,

    test_new_room_full_heal_and_shimmer_ward_blocks_damage_and_projectile = function()
        local _, _, Registry, _, _, Seal = setup()
        local def = Registry.GetByKey("t_bethany")
        local p = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B)
        p:AddCollectible(def.itemId, 0, true)

        local wisp = p:AddItemWisp(CollectibleType.COLLECTIBLE_SPOON_BENDER, p.Position)
        wisp.MaxHitPoints = 4
        wisp.HitPoints = 1

        -- Entering new room heals wisp to full HP and refreshes 1-hit Shimmer Ward
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(wisp.HitPoints == 4, "New room must heal Lemegeton item wisp to full HP")
        assert(Seal.HasShimmerWard(wisp) == true, "New room must grant 1-hit Shimmer Ward")

        -- 1st hit is completely negated by ward
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(360, 280), 40)
        wisp:TakeDamage(2, 0, EntityRef(foe), 0)
        assert(wisp.HitPoints == 4, "Shimmer Ward must completely negate first hit")
        assert(Seal.HasShimmerWard(wisp) == false, "Shimmer Ward must be consumed on hit")

        -- After 15f grace expires, next hit damages the wisp normally
        T.AdvanceFrames(20)
        wisp:TakeDamage(2, 0, EntityRef(foe), 0)
        assert(wisp.HitPoints == 2, "Wisp must take damage normally after ward and grace expire")

        -- Refresh ward on next room and test projectile collision block (must return true + proj:Remove)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(wisp.HitPoints == 4 and Seal.HasShimmerWard(wisp) == true)
        local proj = T.SpawnProjectile(wisp.Position, Vector(-3, 0), foe)
        local colRes = T.TriggerFamiliarCollision(wisp, proj, false)
        assert(colRes == true, "MC_PRE_FAMILIAR_COLLISION ward absorption must return true to cleanly ignore collision")
        assert(not proj:Exists() and proj._dieCalls == 0, "Ward must delete blocked projectile via Remove()")
        assert(wisp.HitPoints == 4 and Seal.HasShimmerWard(wisp) == false)
    end,

    test_three_broken_wisps_fuse_core_star_with_room_exit_guard_stats_and_lasers = function()
        local _, _, Registry, SaveManager = setup()
        local def = Registry.GetByKey("t_bethany")
        local p = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B, { damage = 5.0, maxFireDelay = 10.0, luck = 0.0 })
        p:AddCollectible(def.itemId, 0, true)

        -- Room-exit / non-lethal removals must NEVER count toward shattered wisps
        local safeWisp = p:AddItemWisp(CollectibleType.COLLECTIBLE_SAD_ONION, p.Position)
        T.TriggerPreChangeRoom()
        T.TriggerEntityRemove(safeWisp)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.AdvanceFrames(5)
        assert((SaveManager.GetRelicData(p, "t_bethany").brokenWispCounter or 0) == 0,
            "Room-transition removal must never increment broken wisp count")

        -- Genuinely shatter 3 item wisps in combat
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 200)
        for _ = 1, 3 do
            local w = p:AddItemWisp(CollectibleType.COLLECTIBLE_SAD_ONION, p.Position)
            w:TakeDamage(1, 0, EntityRef(foe), 0) -- pop ward
            T.AdvanceFrames(20)
            w:TakeDamage(10, 0, EntityRef(foe), 0) -- lethal shatter
        end

        local rData = SaveManager.GetRelicData(p, "t_bethany")
        assert(rData.coreStarCount == 1, "3 shattered item wisps must fuse into 1 immortal Solomon Core Star, got " .. tostring(rData.coreStarCount))

        -- Permanent stats from 1 Core Star (+0.45 dmg, +0.20 flat TPS, +0.5 luck)
        p.Damage = 5.0
        p.MaxFireDelay = 10.0
        p.Luck = 0.0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 5.45, 1e-2), "Expected +0.45 damage per Core Star, got " .. tostring(p.Damage))
        assert(approxEqual(p.Luck, 0.5, 1e-2), "Expected +0.5 luck per Core Star, got " .. tostring(p.Luck))
        assert(p.MaxFireDelay < 10.0, "Expected +0.20 flat TPS per Core Star")

        -- Periodic starlight laser fires in combat (60f interval)
        local hpBefore = foe.HitPoints
        T.AdvanceFrames(65)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(foe.HitPoints < hpBefore, "Core Star must fire periodic Starlight Laser damaging enemies")
        local beams = Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.LIGHT_BEAM)
        assert(#beams >= 1 and beams[#beams].DisableFollowParent == true and beams[#beams]._recalcSamplesCalled == true and beams[#beams].CollisionDamage == 0,
            "Core Star laser must set DisableFollowParent, RecalculateSamplesNextUpdate, and CollisionDamage=0")

        -- Render overlay runs safely and skips water reflection pass
        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.FireCallback(ModCallbacks.MC_POST_RENDER)
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        T.FireCallback(ModCallbacks.MC_POST_RENDER)

        -- Save & Continue preserves Core Stars and reconciles stats
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        p.Damage = 5.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.Damage, 5.45, 1e-2), "Core Star permanent stats must survive Save & Continue")
    end,

    test_lemegeton_use_triggers_full_squad_wisp_and_core_star_volley = function()
        local _, _, Registry, SaveManager = setup()
        local def = Registry.GetByKey("t_bethany")
        local p = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B, { damage = 6.0 })
        p:AddCollectible(def.itemId, 0, true)

        local rData = SaveManager.GetRelicData(p, "t_bethany")
        rData.coreStarCount = 1
        p:AddItemWisp(CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 260))
        p:AddItemWisp(CollectibleType.COLLECTIBLE_SPOON_BENDER, Vector(340, 260))
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 200)

        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        local beamsBefore = #Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.LIGHT_BEAM)
        local hpBefore = foe.HitPoints

        p:UseActiveItem(CollectibleType.COLLECTIBLE_LEMEGETON, 0, ActiveSlot.SLOT_POCKET)

        local tearsNow = Isaac.FindByType(EntityType.ENTITY_TEAR)
        local beamsNow = Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.LIGHT_BEAM)
        assert(#tearsNow - tearsBefore == 2, "Expected 2 homing tears from 2 item wisps on Lemegeton volley, got " .. tostring(#tearsNow - tearsBefore))
        for i = tearsBefore + 1, #tearsNow do
            assert(tearsNow[i].Height == -23.75 and tearsNow[i]:HasTearFlags(TearFlags.TEAR_HOMING))
        end
        assert(#beamsNow - beamsBefore == 1, "Expected 1 Starlight Laser from Core Star on Lemegeton volley")
        assert(approxEqual(hpBefore - foe.HitPoints, 6.0 * 1.6, 0.1), "Expected 1.6x controlled Core Star volley damage")
    end,

    test_mid_run_pickup_heals_existing_wisps_and_core_stars_skip_fresh_corpses = function()
        local _, _, Registry, SaveManager, _, Seal = setup()
        local def = Registry.GetByKey("t_bethany")
        local p = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B, { damage = 10.0 })

        -- Wisp already exists and is damaged BEFORE picking up Seal of Solomon mid-run
        local preWisp = p:AddItemWisp(CollectibleType.COLLECTIBLE_SAD_ONION, p.Position)
        preWisp.MaxHitPoints = 4
        preWisp.HitPoints = 1
        assert(Seal.HasShimmerWard(preWisp) == false)

        p:AddCollectible(def.itemId, 0, true)
        assert(preWisp.HitPoints == 4 and Seal.HasShimmerWard(preWisp) == true,
            "Mid-run Seal of Solomon pickup must immediately heal and ward existing item wisps")

        -- 2 Core Stars with 1 weak enemy (5 HP) and 1 living enemy (100 HP):
        -- Star #1 kills weakFoe, Star #2 MUST re-target livingFoe instead of shooting weakFoe's corpse!
        SaveManager.GetRelicData(p, "t_bethany").coreStarCount = 2
        local weakFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 280), 5)
        local liveFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 100)
        T.AdvanceFrames(65)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(weakFoe:IsDead(), "Star #1 must kill weakFoe")
        assert(liveFoe.HitPoints < 100, "Star #2 must re-check living enemies and target liveFoe instead of shooting weakFoe's corpse")
    end,
}
