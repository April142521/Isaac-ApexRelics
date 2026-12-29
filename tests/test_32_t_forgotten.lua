local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.32_t_forgotten"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local Ossuary = require("scripts.items.tainted.32_t_forgotten")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTForgotten", 1)
    SaveManager.Init(mod)
    Ossuary.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, Ossuary
end

local function createTForgottenPair(opts)
    opts = opts or {}
    local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL_B, {
        controllerIndex = opts.controllerIndex or 0,
        position = opts.pos or Vector(120, 280),
        damage = opts.damage or 5.0,
    })
    local body = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN_B, {
        controllerIndex = opts.controllerIndex or 0,
        position = opts.pos or Vector(120, 280),
        damage = opts.damage or 5.0,
        boneHearts = 3,
        hearts = 0,
        maxHearts = 0,
    })
    soul:SetOtherTwin(body)
    body:SetOtherTwin(soul)
    soul:SetMainTwin(body)
    body:SetMainTwin(body)
    return soul, body
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-2)
end

return {
    test_non_holder_ignored = function()
        local _, _, _, SaveManager = setup()
        local soul, body = createTForgottenPair()
        soul:SetHeldEntity(body)

        local finalVel = T.TriggerEntityThrow(soul, body, Vector(10, 0))
        assert(approxEqual(finalVel.X, 10.0), "Non-holder throw velocity must not change")

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 100)
        body.Position = Vector(250, 280)
        body.Velocity = Vector(0, 0)
        body:ClearEntityFlags(EntityFlag.FLAG_THROWN)
        T.AdvanceFrames(6)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, body)
        assert(foe.HitPoints == 100, "Non-holder must not trigger meteor shockwave")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(body)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_forgotten == nil)
    end,

    test_twin_relic_boosts_throw_scales_shockwave_by_distance_and_smashes_safe_rocks = function()
        local _, _, Registry = setup()
        local def = Registry.GetByKey("t_forgotten")
        local soul, body = createTForgottenPair({ pos = Vector(100, 280), damage = 10.0 })
        -- Real Repentance puts collectibles on T. Forgotten body while T. Soul throws it
        body:AddCollectible(def.itemId, 0, true)

        -- Velocity boost (1.55x) and cap (<= 28.0)
        soul:SetHeldEntity(body)
        local vel1 = T.TriggerEntityThrow(soul, body, Vector(12, 0))
        assert(approxEqual(vel1.X, 18.6, 0.1), "Expected 1.55x throw velocity boost (18.6), got " .. tostring(vel1.X))

        -- Short throw landing at 40px
        local shortFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(150, 280), 200)
        T.AdvanceFrames(5)
        body.Position = Vector(140, 280)
        body.Velocity = Vector(0.5, 0)
        body:ClearEntityFlags(EntityFlag.FLAG_THROWN)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, body)
        local shortDmg = 200 - shortFoe.HitPoints
        assert(shortDmg > 0, "Short throw landing must deal meteor shockwave damage")

        -- Long throw (240px) deals significantly higher distance-scaled damage + clears bullets + smashes safe rocks only
        T.AdvanceFrames(10)
        body.Position = Vector(100, 280)
        soul.Position = Vector(100, 280)
        soul:SetHeldEntity(body)
        local velCapped = T.TriggerEntityThrow(soul, body, Vector(25, 0))
        assert(velCapped:Length() <= 28.05, "Throw velocity must cap at <= 28.0, got " .. tostring(velCapped:Length()))

        local longFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 280), 200)
        local proj = T.SpawnProjectile(Vector(360, 280), Vector(-2, 0), longFoe)
        local normalRock = T.SetGridEntity(Vector(320, 280), GridEntityType.GRID_ROCK)
        local metalBlock = T.SetGridEntity(Vector(360, 240), GridEntityType.GRID_ROCKB)
        local wallTile = T.SetGridEntity(Vector(320, 240), GridEntityType.GRID_WALL)
        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)

        T.AdvanceFrames(6)
        body.Position = Vector(340, 280)
        body.Velocity = Vector(0.5, 0)
        body:ClearEntityFlags(EntityFlag.FLAG_THROWN)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, body)

        local longDmg = 200 - longFoe.HitPoints
        assert(longDmg > shortDmg * 1.5, "Long-distance meteor shockwave (" .. longDmg .. ") must scale far above short throw (" .. shortDmg .. ")")
        assert(not proj:Exists() and proj._dieCalls == 0, "Meteor shockwave must clear enemy projectiles via Remove()")
        assert(normalRock._destroyed == true, "Meteor shockwave must smash destructible GRID_ROCK")
        assert(metalBlock._destroyed ~= true, "Meteor shockwave must NEVER smash GRID_ROCKB metal blocks")
        assert(wallTile._destroyed ~= true, "Meteor shockwave must NEVER smash GRID_WALL")

        local boneShards = 0
        local allTears = Isaac.FindByType(EntityType.ENTITY_TEAR)
        for i = tearsBefore + 1, #allTears do
            if allTears[i].Variant == TearVariant.BONE then
                boneShards = boneShards + 1
                assert(allTears[i].Height == -23.75, "Bone shard tear must be airborne Height == -23.75")
            end
        end
        assert(boneShards == 4, "Expected 4 airborne bone shard tears on meteor shockwave, got " .. tostring(boneShards))
    end,

    test_wall_grid_collision_triggers_meteor_shockwave = function()
        local _, _, Registry = setup()
        local def = Registry.GetByKey("t_forgotten")
        local soul, body = createTForgottenPair({ pos = Vector(120, 280), damage = 8.0 })
        body:AddCollectible(def.itemId, 0, true)

        soul:SetHeldEntity(body)
        T.TriggerEntityThrow(soul, body, Vector(14, 0))
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 280), 200)
        local wall = T.SetGridEntity(Vector(360, 280), GridEntityType.GRID_WALL)

        T.AdvanceFrames(4)
        body.Position = Vector(345, 280)
        T.TriggerPlayerGridCollision(body, wall:GetGridIndex(), wall)
        assert(foe.HitPoints < 200, "Wall impact during throw must detonate Bone Meteor Shockwave")
    end,

    test_catch_triggers_throw_frenzy_and_single_auto_ricochet = function()
        local _, _, Registry, _, _, Ossuary = setup()
        local def = Registry.GetByKey("t_forgotten")
        local soul, body = createTForgottenPair({ pos = Vector(140, 280), damage = 10.0 })
        body:AddCollectible(def.itemId, 0, true)

        -- Skeleton on ground -> tick -> Soul picks it up -> Throw Frenzy activates (90 frames)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul)
        assert(Ossuary.IsThrowFrenzyActive(soul) == false)

        soul:SetHeldEntity(body)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul)
        assert(Ossuary.IsThrowFrenzyActive(soul) == true, "Catching skeleton must trigger 3s Throw Frenzy")

        -- Throw during Frenzy toward foe1; foe2 is above at (300, 160), foe3 is farther at (480, 160)
        local foe1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 280), 200)
        local foe2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 160), 200)
        local foe3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(480, 160), 200)

        T.TriggerEntityThrow(soul, body, Vector(12, 0))
        T.AdvanceFrames(3)
        body.Position = Vector(300, 280)

        -- First hit ricochets skeleton directly toward nearest other foe (foe2 at Y=160 -> Velocity.Y < -10)
        T.TriggerPlayerCollision(body, foe1, false)
        assert(foe1.HitPoints < 200, "Piercing throw hit must damage first enemy")
        assert(body.Velocity.Y < -10.0, "Frenzy throw must auto-ricochet toward nearest other enemy (foe2), got Vel=" .. tostring(body.Velocity))

        -- Real Isaac clears FLAG_THROWN on hitting foe1 while body is still flying fast (Velocity.Y = -18) toward foe2!
        -- Ticking PEFFECT_UPDATE mid-ricochet MUST NOT prematurely detonate at foe1!
        body:ClearEntityFlags(EntityFlag.FLAG_THROWN)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, body)
        assert(foe2.HitPoints == 200, "Ricocheting body at speed 18 must NOT prematurely detonate before reaching foe2")

        -- Second hit on foe2 detonates shockwave and does NOT ricochet a second time toward foe3
        T.AdvanceFrames(3)
        body.Position = Vector(300, 160)
        T.TriggerPlayerCollision(body, foe2, false)
        assert(foe2.HitPoints < 200, "Ricocheted slam must damage second enemy")
        assert(body.Velocity.X < 10.0, "Auto-ricochet must happen strictly once per throw (no second bounce toward foe3)")

        -- Frenzy expires after 90 frames
        T.AdvanceFrames(95)
        assert(Ossuary.IsThrowFrenzyActive(soul) == false, "Throw Frenzy must expire after 3s (90 frames)")
    end,

    test_coop_soul_does_not_get_frenzy_from_other_players_skeleton = function()
        local _, _, Registry, _, _, Ossuary = setup()
        local def = Registry.GetByKey("t_forgotten")
        local soul1, body1 = createTForgottenPair({ controllerIndex = 0, pos = Vector(140, 280) })
        local _soul2, body2 = createTForgottenPair({ controllerIndex = 1, pos = Vector(240, 280) })
        body1:AddCollectible(def.itemId, 0, true)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul1)
        -- Suppose soul1 holds P2's body2 instead of its own twin body1
        soul1:SetHeldEntity(body2)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul1)
        assert(Ossuary.IsThrowFrenzyActive(soul1) == false,
            "Co-op catch check must match own twin via GetPtrHash, not arbitrary PLAYER_THEFORGOTTEN_B")
    end,
}
