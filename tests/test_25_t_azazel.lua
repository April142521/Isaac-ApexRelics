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
    local Hemoptysis = loadFresh("scripts.items.tainted.25_t_azazel")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTAzazel", 1)
    SaveManager.Init(mod)
    Hemoptysis.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Hemoptysis, Registry, SaveManager, mod
end

return {
    test_brimstone_hitting_cursed_enemy_refracts_to_up_to_3_nearby_enemies_and_spreads_curse = function()
        local _Hemoptysis, Registry = setupModule()
        local def = Registry.GetByKey("t_azazel")
        local player = T.CreatePlayer(PlayerType.PLAYER_AZAZEL_B, {
            position = Vector(150, 260),
            damage = 6.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        local primary = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(250, 260), 100, {
            entityFlags = EntityFlag.FLAG_BRIMSTONE_MARKED,
        })
        local near1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 220), 50)
        local near2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(350, 260), 50)
        local near3 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 310), 50)
        local near4 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(490, 260), 50) -- 4th within 280 -> capped at 3 nearest
        local tooFar = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(620, 260), 50) -- > 280

        local thinBeam = T.SpawnLaser(LaserVariant.THIN_RED, player.Position, 0, player, { timeout = 15 })
        T.TriggerLaserCollision(thinBeam, primary)

        local forks = {}
        for _, l in ipairs(Isaac.FindByType(EntityType.ENTITY_LASER)) do
            if l:GetData().ApexHemoptysisFork == true then
                forks[#forks + 1] = l
            end
        end
        assert(#forks == 3, "Expected 3 forked brimstone beams, got " .. #forks)
        for _, f in ipairs(forks) do
            assert(f.DisableFollowParent == true, "Forked laser must set DisableFollowParent = true")
            assert(f._recalcSamplesCalled == true, "Forked laser must call RecalculateSamplesNextUpdate()")
            assert(f.Variant == LaserVariant.THICK_RED, "Forked laser must be THICK_RED")
            assert(approxEqual(f.Position.X, primary.Position.X, 1e-3) and approxEqual(f.Position.Y, primary.Position.Y, 1e-3))
        end

        assert(near1:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and approxEqual(near1.HitPoints, 50 - 5.1, 1e-3))
        assert(near2:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and approxEqual(near2.HitPoints, 50 - 5.1, 1e-3))
        assert(near3:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and approxEqual(near3.HitPoints, 50 - 5.1, 1e-3))
        assert(not near4:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and near4.HitPoints == 50)
        assert(not tooFar:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and tooFar.HitPoints == 50)
    end,

    test_forked_beam_and_extra_source_never_recursively_refract_and_respect_cooldown = function()
        local _Hemoptysis, Registry = setupModule()
        local def = Registry.GetByKey("t_azazel")
        local player = T.CreatePlayer(PlayerType.PLAYER_AZAZEL_B, {
            position = Vector(150, 260),
            damage = 6.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        -- Uncursed target never triggers refraction
        local uncursed = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(250, 260), 100)
        local neighbor = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 260), 50)
        local thinBeam = T.SpawnLaser(LaserVariant.THIN_RED, player.Position, 0, player, { timeout = 15 })
        T.TriggerLaserCollision(thinBeam, uncursed)
        assert(#Isaac.FindByType(EntityType.ENTITY_LASER) == 1, "Uncursed target must not refract")

        -- Mark target cursed, refract once, then immediately hit again (cooldown) and hit with fork beam (anti-recursion)
        uncursed:AddEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED)
        T.TriggerLaserCollision(thinBeam, uncursed)
        local forks = {}
        for _, l in ipairs(Isaac.FindByType(EntityType.ENTITY_LASER)) do
            if l:GetData().ApexHemoptysisFork == true then
                forks[#forks + 1] = l
            end
        end
        assert(#forks == 1)

        -- Immediate repeat collision within 15f cooldown -> still 1 fork
        T.TriggerLaserCollision(thinBeam, uncursed)
        -- Fork hitting now-cursed neighbor via collision AND via 1.0.12e MC_ENTITY_TAKE_DMG (where extraSource is dropped!)
        -- while primary thinBeam is STILL active MUST NEVER recursively refract!
        local thirdEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(380, 260), 50)
        T.AdvanceFrames(20)
        T.TriggerLaserCollision(forks[1], neighbor)
        neighbor:TakeDamage(5.0, DamageFlag.DAMAGE_LASER, { Entity = player }, 0, forks[1])

        local forkCountAfter = 0
        for _, l in ipairs(Isaac.FindByType(EntityType.ENTITY_LASER)) do
            if l:GetData().ApexHemoptysisFork == true then
                forkCountAfter = forkCountAfter + 1
            end
        end
        assert(forkCountAfter == 1, "Forked beams and 1.0.12e MC_ENTITY_TAKE_DMG hits must NEVER recursively refract, got " .. forkCountAfter)
        assert(not thirdEnemy:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED),
            "Third enemy must NOT be cursed by exponential fork-beam recursion")
    end,

    test_cursed_enemy_death_spawns_corrosive_blood_mist_that_curses_passersby = function()
        local Hemoptysis, Registry = setupModule()
        local def = Registry.GetByKey("t_azazel")
        local player = T.CreatePlayer(PlayerType.PLAYER_AZAZEL_B, {
            position = Vector(150, 260),
            damage = 6.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        local cursedFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(280, 260), 10, {
            entityFlags = EntityFlag.FLAG_BRIMSTONE_MARKED,
        })
        cursedFoe:Kill()

        assert(Hemoptysis.GetMistCount() == 1, "Killing cursed enemy must spawn 1 corrosive blood mist zone")
        assert(#Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.SMOKE_CLOUD) == 0,
            "Blood mist must use non-damaging visual EffectVariant.MIST, never damaging SMOKE_CLOUD")

        local passerby = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320, 260), 50) -- dist 40 <= 88
        local farFoe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 260), 50)   -- dist 170 > 88

        T.AdvanceFrames(10)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(passerby:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED), "Mist must re-apply blood curse to passing enemies")
        assert(passerby:HasEntityFlags(EntityFlag.FLAG_POISON), "Mist must poison passing enemies")
        assert(approxEqual(passerby.HitPoints, 50 - 2.1, 1e-3), "Mist must deal 0.35x corrosive damage")
        assert(not farFoe:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED) and farFoe.HitPoints == 50)

        -- Room change clears mist zones
        T.TriggerPreChangeRoom()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(Hemoptysis.GetMistCount() == 0, "Room change must clear active mist zones")
    end,

    test_non_holder_isolation = function()
        local Hemoptysis, _Registry, SaveManager = setupModule()

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_AZAZEL_B, { controllerIndex = 1, position = Vector(500, 260) })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(540, 260), 50, {
            entityFlags = EntityFlag.FLAG_BRIMSTONE_MARKED,
        })
        local nb = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(580, 260), 50)
        local beam = T.SpawnLaser(LaserVariant.THIN_RED, nonHolder.Position, 0, nonHolder, { timeout = 15 })
        T.TriggerLaserCollision(beam, foe)
        assert(not nb:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED))
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_azazel == nil)
        assert(Hemoptysis.GetMistCount() == 0)
    end,

    test_refraction_uses_real_entity_ref_and_rep_plus_sneeze_resolves_owner_player = function()
        local _Hemoptysis, Registry = setupModule()
        local def = Registry.GetByKey("t_azazel")
        local player = T.CreatePlayer(PlayerType.PLAYER_AZAZEL_B, {
            position = Vector(150, 260),
            damage = 6.0,
        })
        player:AddCollectible(def.itemId, 0, true)

        local primary = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(250, 260), 100, {
            entityFlags = EntityFlag.FLAG_BRIMSTONE_MARKED,
        })
        local near = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 260), 50)
        local thinBeam = T.SpawnLaser(LaserVariant.THIN_RED, player.Position, 0, player, { timeout = 15 })
        T.TriggerLaserCollision(thinBeam, primary)
        assert(near._lastDamageSource ~= nil and near._lastDamageSource._isEntityRef == true,
            "Refraction burst TakeDamage must pass a real EntityRef")

        -- Rep+ MC_POST_BRIMSTONE_SNEEZE passes Entity (e.g. player or familiar) and must resolve owner via ResolveOwnerPlayer
        if ModCallbacks.MC_POST_BRIMSTONE_SNEEZE ~= nil then
            local fam = T.SpawnFamiliar(FamiliarVariant.INCUBUS, 0, Vector(155, 260), player)
            local sneezeTarget = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(230, 260), 50)
            T.FireCallback(ModCallbacks.MC_POST_BRIMSTONE_SNEEZE, nil, fam)
            assert(sneezeTarget:HasEntityFlags(EntityFlag.FLAG_BRIMSTONE_MARKED),
                "MC_POST_BRIMSTONE_SNEEZE must resolve owner player from non-player Entity source")
        end
    end,
}
