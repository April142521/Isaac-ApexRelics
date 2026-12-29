local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupForgotten()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("ForgottenRelicTest", 1)
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local MarrowResonance = loadFresh("scripts.items.normal.15_forgotten")
    MarrowResonance.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, MarrowResonance
end

return {
    test_form_switch_shockwave_clears_bullets_damages_foes_and_stacks_resonance_with_decay = function()
        local _, _, Registry, _, Utils, MarrowResonance = setupForgotten()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        assert(approxEqual(MarrowResonance.GetResonanceDamageMult(0), 1.0))
        assert(approxEqual(MarrowResonance.GetResonanceDamageMult(3), 1.45))
        assert(approxEqual(MarrowResonance.GetResonanceDamageMult(5), 1.75))
        assert(approxEqual(MarrowResonance.GetResonanceDamageMult(9), 1.75))
        assert(approxEqual(MarrowResonance.GetResonanceFlatTps(2), 0.70))
        assert(approxEqual(MarrowResonance.GetResonanceFlatTps(5), 1.75))

        local player = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, {
            controllerIndex = 0,
            position = Vector(320, 280),
            damage = 4.0,
            maxFireDelay = 10.0,
        })
        player:AddCollectible(Registry.GetByKey("forgotten").itemId, 0, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        local nearFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 50)
        local farFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(550, 280), 50)
        local nearProj = T.SpawnProjectile(Vector(420, 280), Vector(-3, 0), nearFoe)
        local farProj = T.SpawnProjectile(Vector(550, 280), Vector(-3, 0), farFoe)

        -- Switch Forgotten -> Soul
        T.AdvanceFrames(15)
        player:ChangePlayerType(PlayerType.PLAYER_THESOUL)
        player.Damage = 4.0
        player.MaxFireDelay = 10.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(not nearProj:Exists() and nearProj._dieCalls == 0, "Form switch must clear enemy bullets within 160 via Remove()")
        assert(farProj:Exists(), "Out-of-radius projectile must remain")
        assert(approxEqual(nearFoe.HitPoints, 50 - 8.0), "Shockwave must deal player.Damage * 2.0 to enemy within 150")
        assert(farFoe.HitPoints == 50, "Far enemy must be untouched")
        assert(approxEqual(player.Damage, 4.0 * 1.15), "Expected 1 Resonance stack (+15% dmg)")
        local ref = { MaxFireDelay = 10.0 }
        Utils.AddFlatTears(ref, 0.35)
        assert(approxEqual(player.MaxFireDelay, ref.MaxFireDelay), "Expected 1 Resonance stack (+0.35 flat TPS)")

        -- 12-frame debounce ignores immediate flip within <12 frames
        T.AdvanceFrames(5)
        player:ChangePlayerType(PlayerType.PLAYER_THEFORGOTTEN)
        player.Damage = 4.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 4.0 * 1.15), "Switch within 12f debounce must not stack again")

        -- After 181 frames without switching, Resonance decays back to 0
        T.AdvanceFrames(181)
        player.Damage = 4.0
        player.MaxFireDelay = 10.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(approxEqual(player.Damage, 4.0), "Resonance stacks must decay after 180 frames")
        assert(approxEqual(player.MaxFireDelay, 10.0))
    end,

    test_controlling_soul_causes_dormant_skeleton_to_deflect_bullets_and_strike_foes = function()
        local _, _, Registry = setupForgotten()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL, {
            controllerIndex = 0,
            position = Vector(200, 280),
            damage = 5.0,
        })
        local skel = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, {
            controllerIndex = 0,
            position = Vector(360, 280),
            damage = 5.0,
            parent = soul,
        })
        soul:SetSubPlayer(skel)
        soul:AddCollectible(Registry.GetByKey("forgotten").itemId, 0, true)

        -- Prime baseline form state on frame 0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 40)
        local p1 = T.SpawnProjectile(Vector(400, 280), Vector(-3, 0), foe)
        local p2 = T.SpawnProjectile(Vector(410, 280), Vector(-3, 0), foe)
        local p3 = T.SpawnProjectile(Vector(415, 280), Vector(-3, 0), foe)

        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        T.AdvanceFrames(24)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, soul)

        assert(not p1:Exists() and not p2:Exists() and not p3:Exists(), "Dormant skeleton auto-swing must clear bullets within 90")
        assert(p1._dieCalls == 0 and p2._dieCalls == 0, "Cleared bullets must use Remove()")
        assert(foe.HitPoints < 40, "Dormant skeleton melee swing must damage enemy within 95")

        local tearsAfter = Isaac.FindByType(EntityType.ENTITY_TEAR)
        local boneCount = #tearsAfter - tearsBefore
        assert(boneCount == 2, "Deflected bone shards must cap at 2 per swing, got " .. tostring(boneCount))
        for i = tearsBefore + 1, #tearsAfter do
            local boneTear = tearsAfter[i]
            assert(boneTear.Variant == TearVariant.BONE, "Deflected tear must be TearVariant.BONE")
            assert(boneTear.Height == -23.75, "Deflected bone tear must be airborne (Height == -23.75)")
            assert(approxEqual(boneTear.CollisionDamage, 5.0 * 0.85))
        end
    end,

    test_controlling_forgotten_bone_club_fires_two_spectral_homing_soul_tears = function()
        local _, _, Registry = setupForgotten()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local forgotten = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, {
            controllerIndex = 0,
            position = Vector(260, 280),
            damage = 6.0,
        })
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, {
            controllerIndex = 1,
            position = Vector(160, 280),
            damage = 6.0,
        })
        forgotten:AddCollectible(Registry.GetByKey("forgotten").itemId, 0, true)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(460, 280), 40)

        -- Non-holder club swing does nothing
        local beforeNon = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        T.TriggerFireBoneClub(nil, nonHolder)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == beforeNon, "Non-holder must not spawn Soul assist tears")

        -- Holder Bone Club swing (rising edge of knife:GetIsSwinging() in MC_POST_KNIFE_UPDATE) fires 2 Soul tears
        local club = T.SpawnKnife(KnifeVariant.BONE_CLUB, 0, forgotten.Position, forgotten, { swinging = false })
        local before = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        T.AdvanceFrames(10)
        T.TriggerKnifeUpdate(club)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == before, "Idle non-swinging club must not fire Soul volley")

        -- Rising edge of swing -> fires 2 airborne spectral homing Soul tears
        club:SetSwinging(true)
        T.TriggerKnifeUpdate(club)
        local after = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#after - before == 2, "Expected 2 overhead Soul assist tears on Bone Club swing rising edge, got " .. tostring(#after - before))

        -- Staying mid-swing on subsequent frames does NOT re-trigger until next swing
        T.AdvanceFrames(10)
        T.TriggerKnifeUpdate(club)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == #after, "Continuing same swing must not re-fire")

        -- Holding fire direction without swinging (charging throw) must NOT fire Soul volley
        forgotten._fireDirection = 2
        T.AdvanceFrames(25)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, forgotten)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == #after, "Holding charge without swinging must not spam Soul tears")

        -- Throwing the bone club (rising edge of IsFlying()) fires another 2-tear volley
        club:SetSwinging(false)
        T.TriggerKnifeUpdate(club)
        T.AdvanceFrames(10)
        club:SetFlying(true)
        T.TriggerKnifeUpdate(club)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == #after + 2, "Expected 2 Soul tears on thrown Bone Club rising edge")

        for i = before + 1, #after do
            local t = after[i]
            assert(t.Height == -23.75, "Soul assist tear must be airborne")
            assert(t:HasTearFlags(TearFlags.TEAR_SPECTRAL), "Soul assist tear must be TEAR_SPECTRAL")
            assert(t:HasTearFlags(TearFlags.TEAR_HOMING), "Soul assist tear must be TEAR_HOMING")
            assert(t:GetData().ApexSoulAssist == true)
            assert(t.Velocity.X > 0, "Soul assist tear should aim toward enemy on the right")
            assert(approxEqual(t.CollisionDamage, 6.0 * 0.75))
        end
        assert(foe:Exists())
    end,
}
