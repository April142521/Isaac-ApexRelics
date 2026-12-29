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
    local Cesspool = loadFresh("scripts.items.tainted.22_t_bluebaby")

    Registry.ResolveItemIds()
    local mod = RegisterMod("TestTBlueBaby", 1)
    SaveManager.Init(mod)
    Cesspool.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return Cesspool, Registry, SaveManager, mod
end

return {
    test_element_classification_across_entity_grid_effect_and_spell = function()
        local Cesspool = setupModule()
        assert(Cesspool.ClassifyEntityPoopVariant(EntityPoopVariant.FLAMING) == "fire")
        assert(Cesspool.ClassifyEntityPoopVariant(EntityPoopVariant.STINKY) == "poison")
        assert(Cesspool.ClassifyEntityPoopVariant(EntityPoopVariant.HOLY) == "holy")
        assert(Cesspool.ClassifyEntityPoopVariant(EntityPoopVariant.NORMAL) == "earth")

        assert(Cesspool.ClassifyGridPoopVariant(GridPoopVariant.RED) == "fire")
        assert(Cesspool.ClassifyGridPoopVariant(GridPoopVariant.HOLY) == "holy")
        assert(Cesspool.ClassifyGridPoopVariant(GridPoopVariant.BLACK) == "poison")
        assert(Cesspool.ClassifyGridPoopVariant(GridPoopVariant.NORMAL) == "earth")

        assert(Cesspool.ClassifyEffectVariant(EffectVariant.CREEP_LIQUID_POOP) == "creep")
        assert(Cesspool.ClassifyEffectVariant(EffectVariant.CREEP_SLIPPERY_BROWN) == "creep")
        assert(Cesspool.ClassifyEffectVariant(EffectVariant.FART) == "poison")
        assert(Cesspool.ClassifyEffectVariant(EffectVariant.HALLOWED_GROUND) == "holy")
        assert(Cesspool.ClassifyEffectVariant(EffectVariant.FIRE_WAVE) == "fire")

        assert(Cesspool.ClassifyPoopSpell(PoopSpellType.SPELL_BURNING) == "fire")
        assert(Cesspool.ClassifyPoopSpell(PoopSpellType.SPELL_STINKY) == "poison")
        assert(Cesspool.ClassifyPoopSpell(PoopSpellType.SPELL_HOLY) == "holy")
        assert(Cesspool.ClassifyPoopSpell(PoopSpellType.SPELL_DIARRHEA) == "creep")
    end,

    test_fire_plus_poison_triggers_non_self_damaging_room_magma_burst = function()
        local Cesspool, Registry = setupModule()
        local def = Registry.GetByKey("t_bluebaby")
        local player = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B, {
            hearts = 0,
            maxHearts = 0,
            soulHearts = 6,
            damage = 4.0,
            maxFireDelay = 10,
            poopMana = 1,
            position = Vector(200, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local nearEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 260), 50)
        local farEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(540, 260), 50)
        local proj = T.SpawnProjectile(Vector(250, 260), Vector(-2, 0), nearEnemy)

        T.SpawnEntityPoop(EntityPoopVariant.FLAMING, Vector(220, 260), player)
        T.SpawnEntityPoop(EntityPoopVariant.STINKY, Vector(260, 260), player)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        -- Room-wide 3.5x magma burst (14 dmg) + burn + poison, zero self-damage
        assert(approxEqual(nearEnemy.HitPoints, 50 - 14.0, 1e-3), "Near enemy must take 3.5x magma burst")
        assert(approxEqual(farEnemy.HitPoints, 50 - 14.0, 1e-3), "Far enemy must take room-wide 3.5x magma burst")
        assert(nearEnemy:HasEntityFlags(EntityFlag.FLAG_BURN) and nearEnemy:HasEntityFlags(EntityFlag.FLAG_POISON))
        assert(player:GetSoulHearts() == 6, "Magma burst must NEVER self-damage the player")
        assert(not proj:Exists() and proj._dieCalls == 0, "Magma burst must clear nearby projectiles via Remove()")

        -- Refills +2 poop mana and grants Alchemical Surge (+20% damage, +0.6 flat TPS)
        assert(player:GetPoopMana() == 3, "Expected +2 poop mana refill (1 -> 3), got " .. tostring(player:GetPoopMana()))
        assert(Cesspool.GetReactionCount() == 1)

        player.Damage = 4.0
        player.MaxFireDelay = 10
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(approxEqual(player.Damage, 4.8, 1e-3), "Expected +20% surge damage (4.8), got " .. tostring(player.Damage))
        assert(player.MaxFireDelay < 10, "Expected +0.6 flat TPS surge")
    end,

    test_holy_plus_any_triggers_light_pillars_and_empowered_blue_flies = function()
        local _Cesspool, Registry = setupModule()
        local def = Registry.GetByKey("t_bluebaby")
        local player = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B, {
            soulHearts = 6,
            damage = 4.0,
            position = Vector(200, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 260), 50)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(360, 260), 50)

        T.AddPoop(Vector(220, 260), { variant = GridPoopVariant.HOLY })
        T.SpawnEntityPoop(EntityPoopVariant.NORMAL, Vector(250, 260), player)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)

        assert(approxEqual(e1.HitPoints, 50 - 12.0, 1e-3), "Expected 3.0x holy pillar damage on e1")
        assert(approxEqual(e2.HitPoints, 50 - 12.0, 1e-3), "Expected 3.0x holy pillar damage on e2")
        assert(player:GetNumBlueFlies() == 4, "Expected 4 empowered blue flies, got " .. tostring(player:GetNumBlueFlies()))
        local beams = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.CRACK_THE_SKY)
        assert(#beams >= 2, "Expected CRACK_THE_SKY light pillars")
        assert(beams[1]:GetData().ApexReactionVfx == true, "Reaction pillars must be tagged ApexReactionVfx")
    end,

    test_creep_plus_any_triggers_corrosive_slow_and_prevents_recursive_reaction = function()
        local Cesspool, Registry = setupModule()
        local def = Registry.GetByKey("t_bluebaby")
        local player = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B, {
            soulHearts = 6,
            damage = 5.0,
            position = Vector(200, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(460, 260), 50)
        T.SpawnEffect(EffectVariant.CREEP_LIQUID_POOP, Vector(240, 260), player)
        T.SpawnEffect(EffectVariant.FART, Vector(260, 260), player)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Cesspool.GetReactionCount() == 1)
        assert(approxEqual(foe.HitPoints, 50 - 11.0, 1e-3), "Expected room-wide 2.2x corrosive damage")
        assert(foe:HasEntityFlags(EntityFlag.FLAG_SLOW) and foe:HasEntityFlags(EntityFlag.FLAG_POISON))

        local tears = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#tears == 6, "Expected 6 radial corrosive tears, got " .. #tears)
        assert(tears[1].Height == -23.75, "Radial corrosive tears must have airborne Height == -23.75")

        local greens = Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.PLAYER_CREEP_GREEN)
        assert(#greens >= 1 and greens[1]:GetData().ApexReactionVfx == true)

        -- Anti-recursion: advancing frames & re-running updates must NOT trigger reaction from reaction outputs
        for _ = 1, 5 do
            T.AdvanceFrames(20)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        end
        assert(Cesspool.GetReactionCount() == 1,
            "Reaction outputs must NEVER recursively trigger further reactions, got count=" .. tostring(Cesspool.GetReactionCount()))
    end,

    test_high_tier_charges_promote_basic_poops_and_non_holder_isolation = function()
        local Cesspool, Registry, SaveManager = setupModule()
        local def = Registry.GetByKey("t_bluebaby")
        local player = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B, {
            soulHearts = 6,
            damage = 4.0,
            poopMana = 2,
            position = Vector(200, 260),
        })
        player:AddCollectible(def.itemId, 0, true)

        -- Seed 2 highTierCharges via an initial reaction
        T.SpawnEntityPoop(EntityPoopVariant.FLAMING, Vector(210, 260), player)
        T.SpawnEntityPoop(EntityPoopVariant.STINKY, Vector(230, 260), player)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        local rData = SaveManager.GetRelicData(player, "t_bluebaby")
        assert(rData.highTierCharges == 2, "Expected 2 persisted highTierCharges after reaction")

        -- Advance past reaction throttle and place 2 basic normal poops: highTierCharges promotes them into distinct elements!
        T.AdvanceFrames(20)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 50)
        T.SpawnEntityPoop(EntityPoopVariant.NORMAL, Vector(300, 260), player)
        T.SpawnEntityPoop(EntityPoopVariant.NORMAL, Vector(320, 260), player)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
        assert(Cesspool.GetReactionCount() == 2, "Promoted basic poops must trigger a second elemental reaction")
        assert(foe.HitPoints < 50)

        -- Non-holder isolation
        local nonHolder = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY_B, { controllerIndex = 1, soulHearts = 6 })
        local slot = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(nonHolder)]
        assert(slot == nil or slot.relicData == nil or slot.relicData.t_bluebaby == nil)
    end,
}
