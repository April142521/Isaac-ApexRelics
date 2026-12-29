local T = require("tests.mock_isaac")

local function setup()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
    package.loaded["scripts.items.tainted.34_t_jacob"] = nil

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local Chains = require("scripts.items.tainted.34_t_jacob")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTJacob", 1)
    SaveManager.Init(mod)
    Chains.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Compat, Registry, SaveManager, Utils, Chains
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-2)
end

return {
    test_non_holder_ignored_and_no_save_bloat = function()
        local _, _, _, SaveManager = setup()
        local p = T.CreatePlayer(PlayerType.PLAYER_JACOB_B, { moveSpeed = 1.0 })
        local esau = T.SpawnDarkEsau(Vector(300, 280), { velocity = Vector(10, 0) })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 280), 100)

        foe:TakeDamage(20, 0, EntityRef(esau), 0)
        assert(approxEqual(foe._lastDamageAmount, 20.0), "Non-holder must not double Dark Esau damage")

        local col = T.TriggerPlayerCollision(p, esau, false)
        assert(col ~= true, "Non-holder must not trigger Chain Parry")

        local rs = SaveManager.GetRunState()
        local sk = SaveManager.GetPlayerSlotKey(p)
        local pState = rs.players and rs.players[sk]
        assert(pState == nil or pState.relicData == nil or pState.relicData.t_jacob == nil)
    end,

    test_chained_speed_boost_released_hellfire_2x_damage_and_soul_shards = function()
        local _, _, Registry, SaveManager = setup()
        local def = Registry.GetByKey("t_jacob")
        local p = T.CreatePlayer(PlayerType.PLAYER_JACOB_B, {
            position = Vector(200, 280),
            moveSpeed = 1.0,
            damage = 5.0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_ANIMA_SOLA },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 60 },
            maxCharges = { [ActiveSlot.SLOT_POCKET] = 180 },
        })
        p:AddCollectible(def.itemId, 0, true)

        local esau = T.SpawnDarkEsau(Vector(340, 280), { velocity = Vector(0, 0) })
        local chain = T.SpawnEffect(EffectVariant.ANIMA_CHAIN, Vector(340, 280), p, { parent = esau })

        -- While Dark Esau is chained -> Jacob gets +0.30 MoveSpeed
        p.MoveSpeed = 1.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.MoveSpeed, 1.30, 1e-2), "Expected +0.30 MoveSpeed while Dark Esau is chained, got " .. tostring(p.MoveSpeed))

        -- Release Dark Esau via Anima Sola -> speed boost ends, Dark Esau empowered for hellfire trail
        p:UseActiveItem(CollectibleType.COLLECTIBLE_ANIMA_SOLA, 0, ActiveSlot.SLOT_POCKET)
        chain:Remove()
        p.MoveSpeed = 1.0
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.MoveSpeed, 1.0, 1e-2), "MoveSpeed boost must turn off once Dark Esau is released")

        -- Released Dark Esau charging drops player-owned RED_CANDLE_FLAME hellfire trail
        esau.Velocity = Vector(12, 0)
        for _ = 1, 6 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_NPC_UPDATE, EntityType.ENTITY_DARK_ESAU, esau)
        end
        local flames = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.RED_CANDLE_FLAME)
        assert(#flames >= 1, "Released Dark Esau must leave RED_CANDLE_FLAME hellfire trail")
        assert(flames[1].SpawnerEntity == p, "Hellfire flame must be player-owned so it never hurts Jacob")

        -- Dark Esau deals 2.0x charge damage to hostile enemies and drops a Soul Shard
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 100)
        foe:TakeDamage(20, 0, EntityRef(esau), 0)
        assert(approxEqual(foe._lastDamageAmount, 40.0, 1e-2), "Expected 2.0x Dark Esau charge damage (40), got " .. tostring(foe._lastDamageAmount))

        -- Collect the Soul Shard by moving Jacob onto foe.Position -> +25% Anima Sola charge (+45 -> 105) + +0.35 dmg stack
        p.Position = Vector(400, 280)
        p.Damage = 5.0
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(p:GetActiveCharge(ActiveSlot.SLOT_POCKET) == 105,
            "Expected Soul Shard to add +25% (45) Anima Sola charge (60->105), got " .. tostring(p:GetActiveCharge(ActiveSlot.SLOT_POCKET)))
        local rData = SaveManager.GetRelicData(p, "t_jacob")
        assert(rData.reckoningStacks == 1, "Expected 1 persisted Reckoning stack, got " .. tostring(rData.reckoningStacks))
        assert(approxEqual(p.Damage, 5.35, 1e-2), "Expected +0.35 damage from Soul Shard stack, got " .. tostring(p.Damage))

        -- Save & Continue preserves Reckoning stacks and reconciles damage
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        p.Damage = 5.0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(approxEqual(p.Damage, 5.35, 1e-2), "Reckoning damage stacks must survive Save & Continue")
    end,

    test_once_per_floor_chain_parry_blocks_both_collision_sides_persists_and_resets_next_floor = function()
        local _, _, Registry = setup()
        local def = Registry.GetByKey("t_jacob")
        local p = T.CreatePlayer(PlayerType.PLAYER_JACOB_B, { position = Vector(300, 280) })
        p:AddCollectible(def.itemId, 0, true)

        local esau = T.SpawnDarkEsau(Vector(320, 280), { velocity = Vector(-12, 0) })
        local proj = T.SpawnProjectile(Vector(350, 280), Vector(-3, 0), esau)

        -- 1st collision on Stage 1: Chain Parry intercepts MC_PRE_PLAYER_COLLISION returning true,
        -- rebounds Esau away, binds him for 3s even with FLAG_NO_STATUS_EFFECTS, clears shots, and does NOT mutate player i-frames synchronously
        local res1 = T.TriggerPlayerCollision(p, esau, false)
        assert(res1 == true, "Chain Parry must return true from MC_PRE_PLAYER_COLLISION to prevent Lost transformation")
        assert(p._invulnFrames == 0, "Must NOT mutate player i-frames synchronously inside MC_PRE_PLAYER_COLLISION")
        assert(esau.Velocity.X > 5.0, "Chain Parry must rebound Dark Esau away from Jacob, got Vel=" .. tostring(esau.Velocity))
        assert(not proj:Exists() and proj._dieCalls == 0, "Chain Parry must clear nearby enemy projectiles via Remove()")
        local chains = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.ANIMA_CHAIN)
        assert(#chains >= 1 and chains[1].Target == esau, "Chain Parry must spawn ANIMA_CHAIN with Target = esau")

        -- Even though Dark Esau has FLAG_NO_STATUS_EFFECTS (ignoring AddFreeze) and tries to charge back at Jacob,
        -- onNpcUpdateDarkEsau actively pins his velocity after the initial rebound frames for the 3s bind!
        T.AdvanceFrames(12)
        esau.Velocity = Vector(-15, 0) -- Dark Esau AI tries to resume charging Jacob
        T.FireCallback(ModCallbacks.MC_NPC_UPDATE, EntityType.ENTITY_DARK_ESAU, esau)
        assert(esau.Velocity:Length() < 0.5,
            "Chain Parry must actively hold Dark Esau pinned during 3s bind despite FLAG_NO_STATUS_EFFECTS, got speed=" .. tostring(esau.Velocity:Length()))

        -- During 90f grace window, NPC-side collision is also cleanly ignored (returns true)
        local npcColRes = T.TriggerNpcCollision(esau, p, false)
        assert(npcColRes == true, "MC_PRE_NPC_COLLISION must also ignore Dark Esau during parry grace")

        -- Deferred grace i-frames apply safely on next PEFFECT_UPDATE
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(p._invulnFrames >= 30, "Deferred parry grace cooldown must apply on next PEFFECT_UPDATE")

        -- Save & Continue on SAME floor after grace expires: Chain Parry remains spent for this floor
        T.AdvanceFrames(100)
        p._invulnFrames = 0
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local resSameFloor = T.TriggerPlayerCollision(p, esau, false)
        assert(resSameFloor ~= true, "Chain Parry is strictly once per floor even across Save & Continue")

        -- Forget Me Now / real MC_POST_NEW_LEVEL on SAME stage resets Chain Parry when gameStarted == true!
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        local resResetSameStage = T.TriggerNpcCollision(esau, p, false)
        assert(resResetSameStage == true, "Real MC_POST_NEW_LEVEL (e.g. Forget Me Now / R Key) must refresh Chain Parry even if stage number matches")

        -- Already-Lost PLAYER_JACOB2_B must not trigger Chain Parry
        Game():GetLevel():SetStage(LevelStage.STAGE2_1, StageType.STAGETYPE_ORIGINAL)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        p:ChangePlayerType(PlayerType.PLAYER_JACOB2_B)
        local resLostForm = T.TriggerPlayerCollision(p, esau, false)
        assert(resLostForm ~= true, "PLAYER_JACOB2_B (already Lost form) must not trigger Chain Parry")
    end,

    test_unreleased_dark_esau_does_not_get_2x_damage_before_anima_release = function()
        local _, _, Registry = setup()
        local def = Registry.GetByKey("t_jacob")
        local p = T.CreatePlayer(PlayerType.PLAYER_JACOB_B)
        p:AddCollectible(def.itemId, 0, true)

        local esau = T.SpawnDarkEsau(Vector(300, 280), { velocity = Vector(10, 0) })
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(330, 280), 100)
        foe:TakeDamage(20, 0, EntityRef(esau), 0)
        assert(approxEqual(foe._lastDamageAmount, 20.0, 1e-2),
            "Unreleased Dark Esau must deal vanilla 1.0x damage until released from Anima Sola, got " .. tostring(foe._lastDamageAmount))
    end,

    test_render_and_reinit_cleanup = function()
        local mod, Compat, Registry, SaveManager, Utils, Chains = setup()
        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.FireCallback(ModCallbacks.MC_POST_RENDER)
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        T.FireCallback(ModCallbacks.MC_POST_RENDER)
        Chains.Init(mod, {
            Compat = Compat,
            Registry = Registry,
            SaveManager = SaveManager,
            Utils = Utils,
        })
        assert(Chains.Key == "t_jacob")
    end,
}
