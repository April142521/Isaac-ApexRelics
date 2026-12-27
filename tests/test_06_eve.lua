local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.06_eve"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.utils"] = nil
end

local function setupEnv(playerOpts, skipRelic, playerType)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Utils = require("scripts.core.utils")
    local CoreOfTheForbidden = require("scripts.items.normal.06_eve")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    CoreOfTheForbidden.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_EVE, opts)
    local relic = Registry.GetByKey("eve")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for eve")
    if not skipRelic then
        player:AddCollectible(relic.itemId, 0, true)
    end

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
        Core = CoreOfTheForbidden,
        player = player,
        relic = relic,
    }
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function tpsFromDelay(delay)
    return 30.0 / (delay + 1.0)
end

local function firePlayerDamage(player, amount, flags, source, countdown)
    return T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, amount, flags or 0, source, countdown or 0)
end

local function fireAddHearts(player, amount, addHealthType, optionalArg)
    return T.FireCallback(ModCallbacks.MC_POST_PLAYER_ADD_HEARTS, nil, player, amount, addHealthType, optionalArg)
end

local function countHalfRedHearts()
    return #Isaac.FindByType(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF)
end

local function captureRenderText(fn)
    local origRenderText = Isaac.RenderText
    local calls = {}
    Isaac.RenderText = function(text, x, y, r, g, b, a)
        calls[#calls + 1] = { text = text, x = x, y = y, r = r, g = g, b = b, a = a }
    end
    fn()
    Isaac.RenderText = origRenderText
    return calls
end

local function assertPlainSaveData(tbl)
    for k, v in pairs(tbl) do
        assert(type(k) == "string" or type(k) == "number", "Non-plain save key type: " .. type(k))
        local tv = type(v)
        assert(tv == "number" or tv == "string" or tv == "boolean",
            "Save data field '" .. tostring(k) .. "' must be plain primitive, got " .. tv)
    end
end

local function killHostileEnemies(count)
    for _ = 1, count do
        local npc = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 280), 10)
        npc:Kill()
    end
end

return {
    test_pure_is_voluntary_red_heart_spend = function()
        local env = setupEnv()
        local C = env.Core

        assert(C.IsVoluntaryRedHeartSpend(nil, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(0, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_FIRE, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_EXPLOSION, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_SPIKES, RoomType.ROOM_DEFAULT) == false)

        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_RED_HEARTS, RoomType.ROOM_DEFAULT) == true)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_IV_BAG, RoomType.ROOM_DEFAULT) == true)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_DEVIL, RoomType.ROOM_DEFAULT) == true)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_CURSED_DOOR, RoomType.ROOM_DEFAULT) == true)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_SPIKES, RoomType.ROOM_SACRIFICE) == true)

        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_RED_HEARTS | DamageFlag.DAMAGE_FAKE, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_IV_BAG | DamageFlag.DAMAGE_FAKE, RoomType.ROOM_DEFAULT) == false)
        assert(C.IsVoluntaryRedHeartSpend(DamageFlag.DAMAGE_SPIKES | DamageFlag.DAMAGE_FAKE, RoomType.ROOM_SACRIFICE) == false)
    end,

    test_voluntary_spend_spawns_ravens_dedupes_and_caps_at_12 = function()
        local env = setupEnv({ hearts = 8, maxHearts = 8 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "eve")

        -- Razor Blade: MC_ENTITY_TAKE_DMG (2) + same-frame MC_POST_PLAYER_ADD_HEARTS (-2, RED=1) -> strictly 2 ravens
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_RED_HEARTS)
        fireAddHearts(p, -2, 1)
        assert(data.floorRavens == 2, "Expected 2 ravens after Razor Blade (no double-count), got " .. tostring(data.floorRavens))

        -- Reversed order on next frame: AddHearts(-2, RED=1) then TakeDamage(2, DAMAGE_RED_HEARTS) -> strictly +2 (total 4)
        T.AdvanceFrames(1)
        fireAddHearts(p, -2, 1)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_RED_HEARTS)
        assert(data.floorRavens == 4, "Expected 4 ravens with reversed same-frame dedupe, got " .. tostring(data.floorRavens))

        -- IV Bag (+1 -> 5)
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_IV_BAG)
        assert(data.floorRavens == 5, "Expected 5 ravens after IV Bag, got " .. tostring(data.floorRavens))

        -- Devil damage (+2 -> 7)
        T.AdvanceFrames(1)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_DEVIL)
        assert(data.floorRavens == 7, "Expected 7 ravens after Devil damage, got " .. tostring(data.floorRavens))

        -- Cursed Door (+1 -> 8)
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_CURSED_DOOR)
        assert(data.floorRavens == 8, "Expected 8 ravens after Cursed Door, got " .. tostring(data.floorRavens))

        -- Spikes in normal room -> NO raven
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_DEFAULT)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_SPIKES)
        assert(data.floorRavens == 8, "Normal room spikes must NOT spawn ravens")

        -- Spikes in Sacrifice Room (+1 -> 9)
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_SACRIFICE)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_SPIKES)
        assert(data.floorRavens == 9, "Sacrifice room spikes must spawn 1 raven, got " .. tostring(data.floorRavens))

        -- DAMAGE_FAKE excluded
        T.AdvanceFrames(1)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_RED_HEARTS | DamageFlag.DAMAGE_FAKE)
        assert(data.floorRavens == 9, "DAMAGE_FAKE must NOT spawn ravens")

        -- Normal enemy combat hit + same-frame AddHearts(-2, RED=1) -> NO ravens
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_DEFAULT)
        firePlayerDamage(p, 2, 0)
        fireAddHearts(p, -2, 1)
        assert(data.floorRavens == 9, "Regular enemy damage must NOT spawn ravens")

        -- Soul heart loss (AddHealthType.SOUL = 4) -> NO ravens
        T.AdvanceFrames(1)
        fireAddHearts(p, -2, 4)
        assert(data.floorRavens == 9, "Soul heart loss must NOT spawn ravens")

        -- Max heart loss outside Devil Room (e.g. Health Down pill, AddHealthType.MAX = 2) -> NO ravens
        T.AdvanceFrames(1)
        fireAddHearts(p, -2, 2)
        assert(data.floorRavens == 9, "Max heart loss outside Devil Room must NOT spawn ravens")

        -- Two separate voluntary spends in same frame without advancing frame still add up
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_IV_BAG)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_RED_HEARTS)
        assert(data.floorRavens == 11, "Two separate TakeDamage spends on same frame must both count (total 11), got " .. tostring(data.floorRavens))

        -- Devil Deal in ROOM_DEVIL (AddHealthType.MAX = 2 + AddHealthType.RED = 1 same frame) caps at 12 without double-counting
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_DEVIL)
        fireAddHearts(p, -2, 2)
        fireAddHearts(p, -2, 1)
        assert(data.floorRavens == 12, "floorRavens must cap at 12, got " .. tostring(data.floorRavens))

        -- Further voluntary spends keep cap at 12
        T.AdvanceFrames(1)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_IV_BAG)
        assert(data.floorRavens == 12, "floorRavens must remain capped at 12")

        assertPlainSaveData(data)
    end,

    test_ravens_persist_across_rooms_reset_on_new_level_boost_tps_and_attack_without_recursion = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, damage = 5.0 })
        local p = env.player
        p.Position = Vector(300, 260)
        local data = env.SaveManager.GetRelicData(p, "eve")

        -- Baseline TPS check
        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        p:EvaluateItems()
        local baseTps = tpsFromDelay(p.MaxFireDelay)
        assert(approxEqual(baseTps, 30.0 / 11.0), "Baseline TPS mismatch")

        -- Spawn 4 ravens
        firePlayerDamage(p, 4, DamageFlag.DAMAGE_RED_HEARTS)
        assert(data.floorRavens == 4)

        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        p:EvaluateItems()
        assert(approxEqual(tpsFromDelay(p.MaxFireDelay), baseTps + 1.0),
            "4 ravens must add +1.0 flat TPS via AddFlatTears, got " .. tostring(tpsFromDelay(p.MaxFireDelay)))

        -- Room transition preserves ravens and TPS boost
        T.FireCallback(ModCallbacks.MC_PRE_CHANGE_ROOM, nil)
        T.ClearRoomEntities()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        assert(data.floorRavens == 4, "Ravens must persist across rooms")

        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        p:EvaluateItems()
        assert(approxEqual(tpsFromDelay(p.MaxFireDelay), baseTps + 1.0), "TPS boost must persist across rooms")

        -- Review Focus #1: Crimson Raven hits hostile enemy for 0.60 * player.Damage with no recursion and 18-frame cooldown
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 260), 100)
        local hits = 0
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            if ent == foe then
                hits = hits + 1
            end
        end)

        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(hits == 4, "Expected 4 ravens to strike once each (no recursion), got " .. tostring(hits))
        assert(approxEqual(foe.HitPoints, 100 - 4 * (5.0 * 0.60)),
            "Expected HP 88.0 after 4 raven strikes (3.0 each), got " .. tostring(foe.HitPoints))

        -- Frames 2..17 (relative +1..+17): all 4 ravens are on 18-frame cooldown
        for _ = 1, 17 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        end
        assert(hits == 4, "Ravens must respect 18-frame attack cooldown, got hits=" .. tostring(hits))

        -- Frame +18: second volley fires
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(hits == 8, "Expected second volley of 4 raven hits at frame +18, got " .. tostring(hits))
        assert(approxEqual(foe.HitPoints, 100 - 8 * (5.0 * 0.60)),
            "Expected HP 76.0 after 8 raven strikes, got " .. tostring(foe.HitPoints))

        -- Render check: skips RENDER_WATER_REFLECT and applies scroll offset subtraction
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) == 0, "Crimson Ravens must skip RENDER_WATER_REFLECT")

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.SetRenderScrollOffset(Vector(20, 15))
        local normalCalls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        assert(#normalCalls >= 4, "Expected at least 4 raven glyph render calls")
        assert(math.abs(normalCalls[1].x - (300 - 20)) < 60, "Raven render X must subtract scroll offset")
        assert(math.abs(normalCalls[1].y - (260 - 15)) < 60, "Raven render Y must subtract scroll offset")

        -- New level resets ravens and removes TPS boost
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        assert(data.floorRavens == 0, "MC_POST_NEW_LEVEL must reset floorRavens to 0")

        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        p:EvaluateItems()
        assert(approxEqual(tpsFromDelay(p.MaxFireDelay), baseTps), "TPS boost must reset on new floor")

        local afterResetCalls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        assert(#afterResetCalls == 0, "No ravens should render after floor reset")
    end,

    test_five_plus_ravens_blood_scythe_transformation = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, damage = 4.0 })
        local p = env.player

        -- At 4 ravens: NO piercing and NO scythe conversion
        firePlayerDamage(p, 4, DamageFlag.DAMAGE_RED_HEARTS)
        p.TearFlags = 0
        p:AddCacheFlags(CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == 0, "4 ravens must NOT grant TEAR_PIERCING")

        local normalTear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, normalTear)
        assert(normalTear.Variant ~= TearVariant.SCHYTHE, "4 ravens must NOT convert tears to SCHYTHE")
        assert(approxEqual(normalTear.Scale, 1.0))
        assert(approxEqual(normalTear.CollisionDamage, 4.0))

        -- 5th raven activates Blood Scythe transformation
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_IV_BAG)
        assert(env.SaveManager.GetRelicData(p, "eve").floorRavens == 5)

        p.TearFlags = 0
        p:AddCacheFlags(CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == TearFlags.TEAR_PIERCING,
            "5+ ravens must grant TEAR_PIERCING in CACHE_TEARFLAG")

        local scytheTear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, scytheTear)
        assert(scytheTear.Variant == TearVariant.SCHYTHE, "5+ ravens must convert tear to TearVariant.SCHYTHE")
        assert(scytheTear:HasTearFlags(TearFlags.TEAR_PIERCING), "Blood Scythe must carry TEAR_PIERCING")
        assert(approxEqual(scytheTear.Scale, 1.2), "Blood Scythe must scale by 1.2x")
        assert(approxEqual(scytheTear.CollisionDamage, 5.0), "Blood Scythe must deal 1.25x damage (4.0 -> 5.0)")
        assert(scytheTear.Color ~= nil and scytheTear.Color.R > scytheTear.Color.G and scytheTear.Color.R > scytheTear.Color.B,
            "Blood Scythe must apply crimson tint")

        -- Re-firing MC_POST_FIRE_TEAR on the same tear must NOT double-scale
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, scytheTear)
        assert(approxEqual(scytheTear.Scale, 1.2), "Duplicate MC_POST_FIRE_TEAR must not double-scale")
        assert(approxEqual(scytheTear.CollisionDamage, 5.0), "Duplicate MC_POST_FIRE_TEAR must not double-boost damage")
    end,

    test_twelve_kills_refund_half_red_heart_bone_heart_rule_and_drop_when_full = function()
        local env = setupEnv({ hearts = 4, maxHearts = 6, boneHearts = 0 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "eve")

        -- 11 hostile kills -> no refund yet; duplicate death & friendly death ignored
        local dupNpc = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 10)
        dupNpc:Kill()
        T.FireCallback(ModCallbacks.MC_POST_NPC_DEATH, dupNpc.Type, dupNpc) -- duplicate death event

        local friendlyNpc = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(430, 280), 10)
        friendlyNpc:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)
        friendlyNpc:Kill()

        killHostileEnemies(10)
        assert(data.killCounter == 11, "Expected killCounter == 11 (deduped, no friendly), got " .. tostring(data.killCounter))
        assert(p:GetHearts() == 4, "Must not heal before 12 kills")
        assert(countHalfRedHearts() == 0)

        -- 12th kill below max heals 1 half red heart
        killHostileEnemies(1)
        assert(data.killCounter == 0, "killCounter must subtract 12 on refund")
        assert(p:GetHearts() == 5, "Expected red hearts 4 -> 5 after 12 kills")
        assert(countHalfRedHearts() == 0, "Must heal directly instead of dropping when below effective max")

        -- Bone heart rule: maxHearts = 4, boneHearts = 1, hearts = 4 => GetEffectiveMaxHearts() = 6
        p:AddMaxHearts(-2)
        p:AddBoneHearts(1)
        p._hearts = 4
        assert(p:GetMaxHearts() == 4 and p:GetEffectiveMaxHearts() == 6)

        killHostileEnemies(12)
        assert(p:GetHearts() == 5, "Must heal into bone heart capacity using GetEffectiveMaxHearts()")
        assert(countHalfRedHearts() == 0, "Must NOT drop HEART_HALF when below GetEffectiveMaxHearts()")

        -- Full effective max: spawn HEART_HALF at feet
        p._hearts = 6
        killHostileEnemies(12)
        assert(p:GetHearts() == 6, "Hearts stay capped at effective max")
        assert(countHalfRedHearts() == 1, "Must spawn HEART_HALF when red hearts are full")

        -- Save & Continue preserves floorRavens + killCounter; fresh run resets both
        firePlayerDamage(p, 3, DamageFlag.DAMAGE_RED_HEARTS)
        killHostileEnemies(5)
        assert(data.floorRavens == 3 and data.killCounter == 5)
        assertPlainSaveData(data)

        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local loaded = env.SaveManager.GetRelicData(p, "eve")
        assert(loaded.floorRavens == 3, "Save & Continue must preserve floorRavens")
        assert(loaded.killCounter == 5, "Save & Continue must preserve killCounter")

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local fresh = env.SaveManager.GetRelicData(p, "eve")
        assert((fresh.floorRavens or 0) == 0, "Fresh run must reset floorRavens")
        assert((fresh.killCounter or 0) == 0, "Fresh run must reset killCounter")
    end,

    test_non_holder_loss_of_relic_idempotent_init_and_real_startup_order = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, damage = 4.0 }, true) -- skipRelic
        local p = env.player

        -- Non-holder unaffected
        firePlayerDamage(p, 6, DamageFlag.DAMAGE_RED_HEARTS)
        local data = env.SaveManager.GetRelicData(p, "eve")
        assert((data.floorRavens or 0) == 0, "Non-holder must not gain ravens")
        killHostileEnemies(12)
        assert((data.killCounter or 0) == 0, "Non-holder must not track kills")
        assert(countHalfRedHearts() == 0)

        local tear = T.SpawnTear(p.Position, Vector(10, 0), p, { damage = 4.0, scale = 1.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, tear)
        assert(tear.Variant ~= TearVariant.SCHYTHE)

        -- Equip relic, double Init idempotency, spawn ravens, then remove relic
        p:AddCollectible(env.relic.itemId, 0, true)
        env.Core.Init(env.mod, env.ctx)
        env.Core.Init(env.mod, env.ctx)

        T.AdvanceFrames(1)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_RED_HEARTS)
        assert(data.floorRavens == 2, "Idempotent Init must not duplicate raven spawns")

        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) >= 2)

        -- Losing the relic clears stale raven runtime state and stops rendering/TPS
        p:RemoveCollectible(env.relic.itemId)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) == 0, "Losing relic must clear rendered Crimson Ravens")

        p.MaxFireDelay = 10.0
        p:AddCacheFlags(CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_TEARFLAG)
        p:EvaluateItems()
        assert(approxEqual(p.MaxFireDelay, 10.0), "Losing relic must remove TPS bonus")
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == 0, "Losing relic must remove TEAR_PIERCING")

        -- Real-engine startup order: MC_POST_NEW_ROOM before MC_POST_GAME_STARTED(true)
        p:AddCollectible(env.relic.itemId, 0, true)
        data.floorRavens = 3
        data.killCounter = 4
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        local persisted = env.SaveManager.GetRelicData(p, "eve")
        assert(persisted.floorRavens == 3, "Real startup order must preserve floorRavens on continue")
        assert(persisted.killCounter == 4, "Real startup order must preserve killCounter on continue")
    end,

    test_cache_sync_after_save_continue_and_glowing_hourglass_rollback = function()
        local env = setupEnv({ hearts = 8, maxHearts = 8, damage = 4.0 })
        local p = env.player
        local baseTps = tpsFromDelay(10.0)

        local fireDelayEvals = 0
        local tearFlagEvals = 0
        env.mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
            if player == p then
                if flag == CacheFlag.CACHE_FIREDELAY then
                    fireDelayEvals = fireDelayEvals + 1
                elseif flag == CacheFlag.CACHE_TEARFLAG then
                    tearFlagEvals = tearFlagEvals + 1
                end
            end
        end)

        -- Spend 2 half-hearts and save a Glowing Hourglass snapshot (floorRavens = 2)
        firePlayerDamage(p, 2, DamageFlag.DAMAGE_RED_HEARTS)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)

        -- Spend 3 more half-hearts (floorRavens = 5 -> +1.25 TPS & TEAR_PIERCING)
        T.AdvanceFrames(1)
        firePlayerDamage(p, 3, DamageFlag.DAMAGE_IV_BAG)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(env.SaveManager.GetRelicData(p, "eve").floorRavens == 5)

        -- Save & Continue: room loads & caches evaluate before MC_POST_GAME_STARTED(true)
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        p.MaxFireDelay = 10.0
        p.TearFlags = 0
        fireDelayEvals = 0
        tearFlagEvals = 0
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        -- Next MC_POST_PEFFECT_UPDATE must automatically re-sync both caches with no extra spend
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(fireDelayEvals == 1, "Save & Continue must trigger CACHE_FIREDELAY sync, got " .. tostring(fireDelayEvals))
        assert(tearFlagEvals == 1, "Save & Continue must trigger CACHE_TEARFLAG sync, got " .. tostring(tearFlagEvals))
        assert(approxEqual(tpsFromDelay(p.MaxFireDelay), baseTps + 1.25),
            "Save & Continue must restore +1.25 TPS for 5 ravens, got " .. tostring(tpsFromDelay(p.MaxFireDelay)))
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == TearFlags.TEAR_PIERCING,
            "Save & Continue must restore TEAR_PIERCING for 5 ravens")

        -- Wait: a steady frame with unchanged floorRavens must NOT spam cache evaluations
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(fireDelayEvals == 1 and tearFlagEvals == 1,
            "Steady frame with unchanged floorRavens must not re-evaluate caches")

        -- Glowing Hourglass rollback (within active run): save at 2 -> spend to 5 -> rollback to 2
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        env.SaveManager.GetRelicData(p, "eve").floorRavens = 2
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)

        T.AdvanceFrames(1)
        firePlayerDamage(p, 3, DamageFlag.DAMAGE_IV_BAG)
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(env.SaveManager.GetRelicData(p, "eve").floorRavens == 5)
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == TearFlags.TEAR_PIERCING)

        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(env.SaveManager.GetRelicData(p, "eve").floorRavens == 2,
            "Glowing Hourglass rollback must restore floorRavens = 2")
        p.MaxFireDelay = 10.0
        p.TearFlags = 0
        fireDelayEvals = 0
        tearFlagEvals = 0

        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(fireDelayEvals == 1, "Hourglass rollback must trigger CACHE_FIREDELAY sync, got " .. tostring(fireDelayEvals))
        assert(tearFlagEvals == 1, "Hourglass rollback must trigger CACHE_TEARFLAG sync, got " .. tostring(tearFlagEvals))
        assert(approxEqual(tpsFromDelay(p.MaxFireDelay), baseTps + 0.50),
            "Hourglass rollback must sync TPS to +0.50 for 2 ravens, got " .. tostring(tpsFromDelay(p.MaxFireDelay)))
        assert((p.TearFlags & TearFlags.TEAR_PIERCING) == 0,
            "Hourglass rollback from 5 -> 2 ravens must drop TEAR_PIERCING")
    end,

    test_non_enemy_ambient_npcs_do_not_increment_kill_counter = function()
        local env = setupEnv({ hearts = 4, maxHearts = 6 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "eve")

        -- Kill 12 fireplaces (Type 33) and 12 shopkeepers (Type 17)
        for _ = 1, 12 do
            local fireplace = T.AddEnemy(33, 0, Vector(400, 260), 10)
            fireplace:Kill()
            local shopkeeper = T.AddEnemy(17, 0, Vector(420, 260), 10)
            shopkeeper:Kill()
        end

        -- Also verify stone/hazard ambient NPC types are excluded
        for _, nonEnemyType in ipairs({ 42, 44, 202, 203, 235, 236, 302 }) do
            local hazard = T.AddEnemy(nonEnemyType, 0, Vector(440, 260), 10)
            hazard:Kill()
        end

        assert((data.killCounter or 0) == 0,
            "Ambient non-enemy NPCs must NOT increment killCounter, got " .. tostring(data.killCounter))
        assert(p:GetHearts() == 4, "Ambient non-enemy NPCs must NOT refund red hearts")
        assert(countHalfRedHearts() == 0, "Ambient non-enemy NPCs must NOT drop HEART_HALF")
    end,

    test_cursed_door_and_sacrifice_spikes_ignore_soul_heart_hits = function()
        local env = setupEnv({ hearts = 6, maxHearts = 6, soulHearts = 2 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "eve")

        -- With soul hearts present, Curse Room door and Sacrifice Room spikes must NOT spawn ravens
        Game():GetRoom():SetType(RoomType.ROOM_DEFAULT)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_CURSED_DOOR)
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_SACRIFICE)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_SPIKES)
        assert((data.floorRavens or 0) == 0,
            "Soul-heart hits on Cursed Door / Sacrifice Spikes must NOT spawn ravens, got " .. tostring(data.floorRavens))

        -- Explicit red-heart spends still count even while soul hearts are present
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_IV_BAG)
        T.AdvanceFrames(1)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_RED_HEARTS)
        assert(data.floorRavens == 2, "Explicit red-heart spends must still spawn ravens with soul hearts present")

        -- Once soul hearts are 0, Curse Room door and Sacrifice Room spikes DO spawn ravens
        p:AddSoulHearts(-2)
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_DEFAULT)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_CURSED_DOOR)
        T.AdvanceFrames(1)
        Game():GetRoom():SetType(RoomType.ROOM_SACRIFICE)
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_SPIKES)
        assert(data.floorRavens == 4, "Red-heart hits on Cursed Door / Sacrifice Spikes (0 soul hearts) must spawn ravens")
    end,
}
