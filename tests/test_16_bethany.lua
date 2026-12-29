local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupBethany(savedJson)
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("BethanyRelicTest", 1)
    if savedJson ~= nil then
        mod:SaveData(savedJson)
    end
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local CodexOfSeraphim = loadFresh("scripts.items.normal.16_bethany")
    CodexOfSeraphim.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, CodexOfSeraphim
end

return {
    test_virtue_wisps_double_hp_strictly_once_for_existing_and_new_wisps = function()
        local _, _, Registry = setupBethany(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local bethany = T.CreatePlayer(PlayerType.PLAYER_BETHANY, { controllerIndex = 0 })
        local existing = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(300, 280), true)
        assert(existing.MaxHitPoints == 4 and existing.HitPoints == 4)

        bethany:AddCollectible(Registry.GetByKey("bethany").itemId, 0, true)
        assert(existing.MaxHitPoints == 8 and existing.HitPoints == 8, "Pre-existing wisp HP must double once")

        -- Repeated peffect updates must NEVER re-double to 16
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)
        assert(existing.MaxHitPoints == 8 and existing.HitPoints == 8, "Wisp HP must never quadruple")

        -- Newly spawned wisp doubles once on MC_FAMILIAR_INIT
        local fresh = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(330, 280), true)
        assert(fresh.MaxHitPoints == 8 and fresh.HitPoints == 8, "New wisp HP must double on spawn")

        -- Wisp with uninitialized MaxHitPoints == 0 during MC_FAMILIAR_INIT must NOT latch prematurely
        local delayed = T.SpawnFamiliar(FamiliarVariant.WISP, CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(350, 280), bethany, { maxHp = 0, hp = 0 })
        delayed.MaxHitPoints = 4
        delayed.HitPoints = 4
        T.AdvanceFrames(15)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)
        assert(delayed.MaxHitPoints == 8 and delayed.HitPoints == 8,
            "Wisp initialized with 0 HP during MC_FAMILIAR_INIT must double once HP becomes > 0")

        -- Save & Continue must NEVER re-double surviving wisps from 8 -> 16
        local savedSeed = fresh.InitSeed
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        fresh._data = {} -- GetData wipes on Continue while engine preserves HP=8 and InitSeed
        fresh.InitSeed = savedSeed
        T.AdvanceFrames(15)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)
        assert(fresh.MaxHitPoints == 8 and fresh.HitPoints == 8,
            "Surviving wisp must NOT re-double from 8 to 16 after Save & Continue, got " .. tostring(fresh.MaxHitPoints))
    end,

    test_combat_shatter_fires_retaliation_beam_and_splits_without_infinite_loop = function()
        local _, _, Registry = setupBethany(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local bethany = T.CreatePlayer(PlayerType.PLAYER_BETHANY, {
            controllerIndex = 0,
            damage = 4.0,
        })
        local def = Registry.GetByKey("bethany")
        bethany:AddCollectible(def.itemId, 0, true)

        -- Deterministic roll < 0.35 to guarantee split on first wisp
        bethany._itemRngs[def.itemId] = {
            RandomFloat = function() return 0.10 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
        }

        local attacker = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 60)
        local wisp = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(340, 280), true)

        -- Attacker damages and kills wisp
        T.AdvanceFrames(20)
        wisp:TakeDamage(10, 0, { Entity = attacker }, 0)

        assert(approxEqual(attacker.HitPoints, 60 - 10.0),
            "Retaliation beam must deal player.Damage * 2.5 to attacker, got HP=" .. tostring(attacker.HitPoints))
        assert(#Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.CRACK_THE_SKY) == 0,
            "Shatter must not triple-stack damaging CRACK_THE_SKY on top of controlled TakeDamage")
        local beams = Isaac.FindByType(EntityType.ENTITY_LASER, LaserVariant.LIGHT_BEAM)
        assert(#beams >= 1 and beams[#beams].CollisionDamage == 0,
            "Visual retaliation LIGHT_BEAM must set CollisionDamage = 0 so damage is not triple-stacked")

        -- Verify 1 split wisp spawned and tagged ApexSplitWisp
        local wisps = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP)
        assert(#wisps == 1, "Expected 1 split replacement wisp, got " .. tostring(#wisps))
        local splitWisp = wisps[1]
        assert(splitWisp:GetData().ApexSplitWisp == true, "Split wisp must be tagged ApexSplitWisp = true")

        -- Shattering the split wisp after cooldown must NOT split again (prevents infinite shatter-split loop)
        T.AdvanceFrames(30)
        splitWisp:TakeDamage(20, 0, { Entity = attacker }, 0)
        local wispsAfter = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP)
        assert(#wispsAfter == 0, "ApexSplitWisp must NOT spawn another split wisp on death")
    end,

    test_room_transition_removal_triggers_zero_retaliation_and_zero_splits = function()
        local _, _, Registry = setupBethany(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local bethany = T.CreatePlayer(PlayerType.PLAYER_BETHANY, {
            controllerIndex = 0,
            damage = 5.0,
        })
        local def = Registry.GetByKey("bethany")
        bethany:AddCollectible(def.itemId, 0, true)
        bethany._itemRngs[def.itemId] = {
            RandomFloat = function() return 0.0 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
        }

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 50)
        local wisp = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(340, 280), true)

        -- Simulate room change removal: MC_PRE_CHANGE_ROOM -> wisp removal
        T.TriggerPreChangeRoom()
        wisp:Remove()

        assert(foe.HitPoints == 50, "Room transition wisp removal must deal ZERO retaliation damage")
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 0,
            "Room transition wisp removal must trigger ZERO splits")

        -- Reset transition flag, then test MC_PRE_ROOM_EXIT, MC_PRE_GAME_EXIT, and non-lethal removal (HitPoints > 0)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local w2 = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(340, 280), true)
        T.TriggerPreRoomExit()
        w2:Remove()
        assert(foe.HitPoints == 50 and #Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 0,
            "MC_PRE_ROOM_EXIT removal must trigger ZERO retaliation and ZERO splits")

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local w3 = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(340, 280), true)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        w3:Remove()
        assert(foe.HitPoints == 50 and #Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 0,
            "MC_PRE_GAME_EXIT removal must trigger ZERO retaliation and ZERO splits")

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local w4 = bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(340, 280), true)
        -- Healthy wisp removed without dying (e.g. 1-room temp wisp expiry) -> HitPoints > 0
        w4:Remove()
        assert(foe.HitPoints == 50 and #Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 0,
            "Non-lethal wisp removal (HitPoints > 0) must trigger ZERO retaliation and ZERO splits")
    end,

    test_eight_wisps_fuse_into_seraphim_grand_wisp_without_shatter_and_shield_fires_spells = function()
        local mod, _, Registry, SaveManager, _, CodexOfSeraphim = setupBethany(nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local bethany = T.CreatePlayer(PlayerType.PLAYER_BETHANY, {
            controllerIndex = 0,
            position = Vector(320, 280),
            damage = 5.0,
        })
        local def = Registry.GetByKey("bethany")
        bethany:AddCollectible(def.itemId, 0, true)
        bethany._itemRngs[def.itemId] = {
            RandomFloat = function() return 0.0 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
        }

        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(460, 280), 100)
        for i = 1, 8 do
            bethany:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(320 + i * 5, 280), true)
        end
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 8)

        -- Advance 15f to run fusion check: 2 outer wisps fuse into 1 Seraphim Grand Wisp with ZERO shatter beams/splits
        T.AdvanceFrames(15)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)

        assert(CodexOfSeraphim.GetSeraphimCount(bethany) == 1,
            "Expected 1 Seraphim Grand Wisp after fusing 2 of 8 wisps, got " .. tostring(CodexOfSeraphim.GetSeraphimCount(bethany)))
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.WISP) == 6,
            "Expected 6 regular wisps remaining after 2-to-1 fusion")
        assert(foe.HitPoints == 100, "Intentional fusion removal must trigger ZERO shatter retaliation damage")

        -- Compute Seraphim orbit pos at frame 55 (angle = 55 * 0.04 = 2.2 rad, radius = 76)
        T.AdvanceFrames(40) -- frame = 55
        local angle = 55 * 0.04
        local seraphPos = Vector(320 + math.cos(angle) * 76, 280 + math.sin(angle) * 76)
        local p1 = T.SpawnProjectile(seraphPos + Vector(10, 0), Vector(-2, 0), foe)
        local p2 = T.SpawnProjectile(seraphPos + Vector(12, 0), Vector(-2, 0), foe)
        local tearsBefore = #Isaac.FindByType(EntityType.ENTITY_TEAR)

        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, bethany)

        -- Micro-shield absorbs strictly 1 projectile per 90-frame recharge
        local remaining = (p1:Exists() and 1 or 0) + (p2:Exists() and 1 or 0)
        assert(remaining == 1, "Micro-shield must absorb strictly 1 projectile before 90f recharge, remaining=" .. tostring(remaining))
        assert(p1._dieCalls == 0 and p2._dieCalls == 0, "Micro-shield must delete projectile via Remove()")

        -- Sacred Light spell fires 1 airborne homing TEAR_LIGHT_FROM_HEAVEN tear at frame 55
        local tearsAfter = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#tearsAfter - tearsBefore == 1, "Expected 1 Seraphim Sacred Light tear fired at frame 55")
        local spellTear = tearsAfter[#tearsAfter]
        assert(spellTear.Height == -23.75)
        assert(spellTear:HasTearFlags(TearFlags.TEAR_HOMING))
        assert(spellTear:HasTearFlags(TearFlags.TEAR_LIGHT_FROM_HEAVEN))
        assert(approxEqual(spellTear.CollisionDamage, 5.0 * 1.6))

        -- Save & Continue preserves seraphimCount
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local savedJson = Isaac.LoadModData(mod)
        local _, _, Reg2, _, _, Codex2 = setupBethany(savedJson)
        local restored = T.CreatePlayer(PlayerType.PLAYER_BETHANY, { controllerIndex = 0 })
        restored:AddCollectible(Reg2.GetByKey("bethany").itemId, 0, false)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(Codex2.GetSeraphimCount(restored) == 1)
        assert(SaveManager ~= nil)
    end,
}
