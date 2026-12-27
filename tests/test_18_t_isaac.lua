local T = require("tests.mock_isaac")

local Q0_ID = 9200
local Q1_ID = 9201
local Q2_ID = 9202
local Q3_A_ID = 9203
local Q3_B_ID = 9204
local Q4_ID = 9205
local QUEST_ID = 9206
local ACTIVE_ID = 9207
local TRINKET_ID = 9208
local EXTRA_Q3_BASE = 9210

local function clearModules()
    package.loaded["scripts.items.tainted.18_t_isaac"] = nil
    package.loaded["scripts.core.compat"] = nil
    package.loaded["scripts.core.registry"] = nil
    package.loaded["scripts.core.save_manager"] = nil
    package.loaded["scripts.core.q5_vfx"] = nil
end

local function setupEnv()
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")

    local Compat = require("scripts.core.compat")
    local Registry = require("scripts.core.registry")
    local SaveManager = require("scripts.core.save_manager")
    local Q5Vfx = require("scripts.core.q5_vfx")
    local EchoingChest = require("scripts.items.tainted.18_t_isaac")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)
    Q5Vfx.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Q5Vfx = Q5Vfx,
    }
    EchoingChest.Init(mod, ctx)

    T.RegisterCollectibleConfig(Q0_ID, { Name = "Mock Q0", Quality = 0, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(Q1_ID, { Name = "Mock Q1", Quality = 1, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(Q2_ID, { Name = "Mock Q2", Quality = 2, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(Q3_A_ID, { Name = "Mock Q3 A", Quality = 3, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(Q3_B_ID, { Name = "Mock Q3 B", Quality = 3, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(Q4_ID, { Name = "Mock Q4", Quality = 4, Type = ItemType.ITEM_PASSIVE })
    T.RegisterCollectibleConfig(QUEST_ID, { Name = "Mock Quest", Quality = 4, Type = ItemType.ITEM_PASSIVE, Tags = ItemConfig.TAG_QUEST })
    T.RegisterCollectibleConfig(ACTIVE_ID, { Name = "Mock Active", Quality = 4, Type = ItemType.ITEM_ACTIVE, MaxCharges = 4 })
    T.RegisterCollectibleConfig(TRINKET_ID, { Name = "Mock Trinket", Quality = 3, Type = ItemType.ITEM_TRINKET })
    for i = 1, 10 do
        T.RegisterCollectibleConfig(EXTRA_Q3_BASE + i, {
            Name = "Mock Extra Q3 " .. tostring(i),
            Quality = 3,
            Type = ItemType.ITEM_PASSIVE,
        })
    end

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC_B, {
        position = Vector(320, 280),
        damage = 3.5,
        maxFireDelay = 10,
        luck = 0,
    })
    local relic = Registry.GetByKey("t_isaac")
    player:AddCollectible(relic.itemId, 0, true)

    return {
        mod = mod,
        ctx = ctx,
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        EchoingChest = EchoingChest,
        player = player,
        relic = relic,
    }
end

local function resetBaseStatsAndEval(player)
    player.Damage = 3.5
    player.MaxFireDelay = 10
    player.Luck = 0
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_LUCK)
    player:EvaluateItems()
end

local function getEchoCoreTears()
    local out = {}
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
        local data = ent:GetData()
        if data and data.ApexEchoCoreTear == true then
            out[#out + 1] = ent
        end
    end
    return out
end

local function clearEchoCoreTears()
    for _, tear in ipairs(getEchoCoreTears()) do
        tear:Remove()
    end
end

local function advancePeffect(player, frames)
    for _ = 1, frames do
        T.AdvanceFrames(1)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, player.Variant, player)
    end
end

return {
    test_echoing_chest_has_quest_tag_non_slot = function()
        local env = setupEnv()
        local cfg = Isaac.GetItemConfig():GetCollectible(env.relic.itemId)
        assert(cfg ~= nil, "Expected ItemConfig entry for Echoing Chest")
        assert((cfg.Tags & ItemConfig.TAG_QUEST) ~= 0, "Echoing Chest must carry TAG_QUEST so it never uses T. Isaac passive slots")
        assert(cfg:HasTags(ItemConfig.TAG_QUEST) == true, "HasTags(TAG_QUEST) must return true")
        assert(env.EchoingChest.Key == "t_isaac", "Expected module Key == 't_isaac'")
        assert(type(env.EchoingChest.Init) == "function", "Expected Init function")
        assert(type(env.EchoingChest._Internal) == "table" and type(env.EchoingChest._Internal.ProcessEvictedItem) == "function",
            "Expected _Internal.ProcessEvictedItem")
    end,

    test_eviction_imprints_quality_scaled_stats_and_echo_core_for_q3_q4 = function()
        local results = {}
        local items = {
            { q = 0, id = Q0_ID, expectCore = 0 },
            { q = 1, id = Q1_ID, expectCore = 0 },
            { q = 2, id = Q2_ID, expectCore = 0 },
            { q = 3, id = Q3_A_ID, expectCore = 1 },
            { q = 4, id = Q4_ID, expectCore = 1 },
        }

        for _, spec in ipairs(items) do
            local env = setupEnv()
            local player = env.player
            player:AddCollectible(spec.id, 0, true)
            player:RemoveCollectible(spec.id)
            resetBaseStatsAndEval(player)

            local data = env.SaveManager.GetRelicData(player, "t_isaac")
            assert(data.imprintedIds[tostring(spec.id)] == true, "Expected string key in imprintedIds for Q" .. spec.q)
            assert(data.imprintedIds[spec.id] == nil, "Must not store numeric key in imprintedIds for Q" .. spec.q)
            assert(data.echoCores == spec.expectCore, "Q" .. spec.q .. " expected echoCores=" .. spec.expectCore .. ", got " .. tostring(data.echoCores))
            assert(data.stats.damage > 0, "Q" .. spec.q .. " expected positive damage bonus")
            assert(data.stats.firedelay > 0, "Q" .. spec.q .. " expected positive firedelay bonus")
            assert(data.stats.luck > 0, "Q" .. spec.q .. " expected positive luck bonus")

            assert(player.Damage > 3.5, "Q" .. spec.q .. " CACHE_DAMAGE should increase player.Damage")
            assert(player.MaxFireDelay < 10, "Q" .. spec.q .. " CACHE_FIREDELAY should lower player.MaxFireDelay")
            assert(player.Luck > 0, "Q" .. spec.q .. " CACHE_LUCK should increase player.Luck")

            results[spec.q] = {
                damage = data.stats.damage,
                firedelay = data.stats.firedelay,
                luck = data.stats.luck,
                cores = data.echoCores,
            }
        end

        for q = 1, 4 do
            assert(results[q].damage > results[q - 1].damage, "Damage gain must scale upward from Q" .. (q - 1) .. " to Q" .. q)
            assert(results[q].firedelay > results[q - 1].firedelay, "Firedelay gain must scale upward from Q" .. (q - 1) .. " to Q" .. q)
            assert(results[q].luck > results[q - 1].luck, "Luck gain must scale upward from Q" .. (q - 1) .. " to Q" .. q)
        end
    end,

    test_filters_skip_invalid_apex_quest_active_trinket_and_puppet = function()
        local env = setupEnv()
        local player = env.player
        local process = env.EchoingChest._Internal.ProcessEvictedItem
        local isaacRelic = env.Registry.GetByKey("isaac")

        local rejectedIds = {
            0,
            -1,
            99999,
            env.relic.itemId,
            isaacRelic.itemId,
            QUEST_ID,
            ACTIVE_ID,
            TRINKET_ID,
        }
        for _, badId in ipairs(rejectedIds) do
            assert(process(player, badId) == false, "Expected ProcessEvictedItem to reject id=" .. tostring(badId))
        end
        assert(process(player, nil) == false, "Expected ProcessEvictedItem to reject nil id")
        assert(process(nil, Q3_A_ID) == false, "Expected ProcessEvictedItem to reject nil player")

        -- Removing filtered items via RemoveCollectible hook must also record nothing
        player:AddCollectible(QUEST_ID, 0, true)
        player:RemoveCollectible(QUEST_ID)
        player:AddCollectible(ACTIVE_ID, 0, true)
        player:RemoveCollectible(ACTIVE_ID)
        player:AddCollectible(isaacRelic.itemId, 0, true)
        player:RemoveCollectible(isaacRelic.itemId)

        -- Puppet player must be skipped both directly and via hook
        local puppet = T.CreatePlayer(PlayerType.PLAYER_ISAAC_B, { parent = player })
        puppet:AddCollectible(env.relic.itemId, 0, true)
        assert(process(puppet, Q4_ID) == false, "Expected ProcessEvictedItem to reject puppet player")
        puppet:AddCollectible(Q4_ID, 0, true)
        puppet:RemoveCollectible(Q4_ID)

        -- Player without Echoing Chest must be ignored by hook
        local bystander = T.CreatePlayer(PlayerType.PLAYER_ISAAC_B)
        bystander:AddCollectible(Q4_ID, 0, true)
        bystander:RemoveCollectible(Q4_ID)

        resetBaseStatsAndEval(player)
        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert(data.echoCores == 0, "Filtered items must not grant Echo Cores")
        assert(data.imprintCount == 0, "Filtered items must not increment imprintCount")
        assert(player.Damage == 3.5 and player.MaxFireDelay == 10 and player.Luck == 0, "Filtered items must not change stats")

        local bystanderData = env.SaveManager.GetRelicData(bystander, "t_isaac")
        assert((bystanderData.echoCores or 0) == 0, "Player without Echoing Chest must not gain Echo Cores")
    end,

    test_anti_swap_exploit_imprints_a_and_b_exactly_once = function()
        local env = setupEnv()
        local player = env.player

        -- Baseline: evict A once and B once in a fresh state
        local baselineEnv = setupEnv()
        local bp = baselineEnv.player
        bp:AddCollectible(Q3_A_ID, 0, true)
        bp:RemoveCollectible(Q3_A_ID)
        bp:AddCollectible(Q4_ID, 0, true)
        bp:RemoveCollectible(Q4_ID)
        resetBaseStatsAndEval(bp)
        local baseDamage, baseDelay, baseLuck = bp.Damage, bp.MaxFireDelay, bp.Luck

        -- Main test: swap A <-> B back and forth 5 times
        env = setupEnv()
        player = env.player
        player:AddCollectible(Q3_A_ID, 0, true)
        for _ = 1, 5 do
            player:RemoveCollectible(Q3_A_ID)
            player:AddCollectible(Q4_ID, 0, true)
            player:RemoveCollectible(Q4_ID)
            player:AddCollectible(Q3_A_ID, 0, true)
        end
        resetBaseStatsAndEval(player)

        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert(data.imprintedIds[tostring(Q3_A_ID)] == true, "Expected A recorded under string key")
        assert(data.imprintedIds[tostring(Q4_ID)] == true, "Expected B recorded under string key")
        assert(data.imprintCount == 2, "Expected exactly 2 unique imprints after 5 swaps, got " .. tostring(data.imprintCount))
        assert(data.echoCores == 2, "Expected exactly 2 Echo Cores (1 for A, 1 for B), got " .. tostring(data.echoCores))
        assert(math.abs(player.Damage - baseDamage) < 1e-6, "Damage must match exactly 1x A + 1x B")
        assert(math.abs(player.MaxFireDelay - baseDelay) < 1e-6, "MaxFireDelay must match exactly 1x A + 1x B")
        assert(math.abs(player.Luck - baseLuck) < 1e-6, "Luck must match exactly 1x A + 1x B")

        -- Direct duplicate call must return false
        assert(env.EchoingChest._Internal.ProcessEvictedItem(player, Q3_A_ID) == false, "Duplicate A must return false")
        assert(env.EchoingChest._Internal.ProcessEvictedItem(player, Q4_ID) == false, "Duplicate B must return false")
    end,

    test_echo_core_orbital_fires_homing_spectral_tears_in_combat_only = function()
        local env = setupEnv()
        local player = env.player
        local room = Game():GetRoom()

        -- Grant 1 Echo Core by evicting a Q3 item
        player:AddCollectible(Q3_A_ID, 0, true)
        player:RemoveCollectible(Q3_A_ID)
        resetBaseStatsAndEval(player)

        -- Cleared room: must NOT fire
        room:SetClear(true)
        T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 40)
        advancePeffect(player, 120)
        assert(#getEchoCoreTears() == 0, "Echo Cores must not fire in cleared rooms")

        -- Uncleared room with NO enemies: must NOT fire
        T.ClearRoomEntities()
        room:SetClear(false)
        advancePeffect(player, 120)
        assert(#getEchoCoreTears() == 0, "Echo Cores must not fire when no active vulnerable enemy exists")

        -- Uncleared room with a near enemy and a far enemy: fires immediately (banked ready tick)
        -- toward the near enemy, then fires again after the 45-frame cadence.
        local nearEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(380, 280), 50)
        T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(120, 280), 50)
        advancePeffect(player, 1)

        local tears = getEchoCoreTears()
        assert(#tears == 1, "Expected 1 Echo Core tear fired for echoCores=1, got " .. tostring(#tears))
        local t = tears[1]
        assert(t:HasTearFlags(TearFlags.TEAR_HOMING), "Echo Core tear must have TEAR_HOMING")
        assert(t:HasTearFlags(TearFlags.TEAR_SPECTRAL), "Echo Core tear must have TEAR_SPECTRAL")
        assert(t.Height <= -20, "Echo Core tear must spawn at airborne Height <= -20 (-23.75), got " .. tostring(t.Height))
        assert(t.FallingSpeed == -2.0, "Echo Core tear FallingSpeed must be -2.0, got " .. tostring(t.FallingSpeed))
        assert(t.Position:Distance(player.Position) > 10, "Echo Core tear must originate from orbital offset around player")
        local toNear = (nearEnemy.Position - t.Position):Normalized()
        local velDir = t.Velocity:Normalized()
        assert(velDir:Dot(toNear) > 0.9, "Echo Core tear should aim toward the nearest vulnerable enemy")
        local singleCoreDamage = t.CollisionDamage

        -- Respects firing interval before the second volley
        advancePeffect(player, 44)
        assert(#getEchoCoreTears() == 1, "Echo Core must respect 45-frame interval before firing again")
        advancePeffect(player, 1)
        assert(#getEchoCoreTears() == 2, "Echo Core should fire second tear after 45 frames")

        -- Emitter cap at 8 visible cores with extra cores scaling orbital tear damage
        clearEchoCoreTears()
        for i = 1, 9 do
            local id = EXTRA_Q3_BASE + i
            player:AddCollectible(id, 0, true)
            player:RemoveCollectible(id)
        end
        resetBaseStatsAndEval(player)
        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert(data.echoCores == 10, "Expected 10 permanent Echo Cores recorded")

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        advancePeffect(player, 60)
        local cappedTears = getEchoCoreTears()
        assert(#cappedTears == 8, "Simultaneous orbital emitters must be capped at 8, got " .. tostring(#cappedTears))
        assert(cappedTears[1].CollisionDamage > singleCoreDamage,
            "Extra Echo Cores beyond 8 must scale orbital tear damage upward")
    end,

    test_save_and_continue_json_roundtrip_preserves_string_keys_and_stats = function()
        local env = setupEnv()
        local player = env.player

        player:AddCollectible(Q3_A_ID, 0, true)
        player:RemoveCollectible(Q3_A_ID)
        player:AddCollectible(Q1_ID, 0, true)
        player:RemoveCollectible(Q1_ID)
        resetBaseStatsAndEval(player)

        local preDamage, preDelay, preLuck = player.Damage, player.MaxFireDelay, player.Luck

        -- Save & Continue JSON round-trip
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert(data.imprintedIds[tostring(Q3_A_ID)] == true, "Expected Q3_A string key preserved after JSON reload")
        assert(data.imprintedIds[tostring(Q1_ID)] == true, "Expected Q1 string key preserved after JSON reload")
        assert(data.echoCores == 1, "Expected echoCores=1 preserved after JSON reload")
        assert(data.imprintCount == 2, "Expected imprintCount=2 preserved after JSON reload")

        resetBaseStatsAndEval(player)
        assert(math.abs(player.Damage - preDamage) < 1e-6, "Damage bonus must persist after Save & Continue")
        assert(math.abs(player.MaxFireDelay - preDelay) < 1e-6, "MaxFireDelay bonus must persist after Save & Continue")
        assert(math.abs(player.Luck - preLuck) < 1e-6, "Luck bonus must persist after Save & Continue")

        -- Re-evicting already imprinted IDs after reload must NOT double-imprint
        player:AddCollectible(Q3_A_ID, 0, true)
        player:RemoveCollectible(Q3_A_ID)
        assert(env.EchoingChest._Internal.ProcessEvictedItem(player, Q1_ID) == false, "Q1 must stay deduplicated after reload")
        resetBaseStatsAndEval(player)

        assert(data.echoCores == 1, "echoCores must remain 1 after reload + duplicate swap")
        assert(data.imprintCount == 2, "imprintCount must remain 2 after reload + duplicate swap")
        assert(math.abs(player.Damage - preDamage) < 1e-6, "Damage must not increase on duplicate eviction after reload")
        assert(math.abs(player.MaxFireDelay - preDelay) < 1e-6, "MaxFireDelay must not change on duplicate eviction after reload")
        assert(math.abs(player.Luck - preLuck) < 1e-6, "Luck must not increase on duplicate eviction after reload")
    end,

    test_cache_firedelay_improves_above_30_tps_and_clamps_at_minus_0_75 = function()
        local env = setupEnv()
        local player = env.player
        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        data.stats = { damage = 0, firedelay = 0.5, luck = 0 }

        -- Incoming MaxFireDelay = -0.4 (50 TPS): must decrease toward -0.75, never clamp up to 0
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay < -0.4, "Expected MaxFireDelay to decrease below -0.4, got " .. tostring(player.MaxFireDelay))
        assert(player.MaxFireDelay >= -0.75, "Expected MaxFireDelay clamped at >= -0.75, got " .. tostring(player.MaxFireDelay))

        -- Extreme bonus clamps cleanly at -0.75 (120 TPS)
        data.stats.firedelay = 500
        player.MaxFireDelay = -0.4
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(math.abs(player.MaxFireDelay - (-0.75)) < 1e-6, "Expected MaxFireDelay clamped at -0.75, got " .. tostring(player.MaxFireDelay))

        -- Already beyond -0.75 (e.g. modded -0.8) must never be raised
        player.MaxFireDelay = -0.8
        player:AddCacheFlags(CacheFlag.CACHE_FIREDELAY)
        player:EvaluateItems()
        assert(player.MaxFireDelay == -0.8, "Expected MaxFireDelay never raised above incoming -0.8, got " .. tostring(player.MaxFireDelay))
    end,

    test_orbital_rendering_handles_render_callback_safely = function()
        local env = setupEnv()
        local player = env.player

        -- 0 cores render
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_RENDER, player.Variant, player, Vector(0, 0))

        -- 10 cores render (capped at 8) with and without renderOffset
        for i = 1, 10 do
            local id = EXTRA_Q3_BASE + i
            player:AddCollectible(id, 0, true)
            player:RemoveCollectible(id)
        end
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_RENDER, player.Variant, player, Vector(0, 0))
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_RENDER, player.Variant, player, nil)

        -- Scrolled-room offset and RENDER_WATER_REFLECT skip verification
        local env2 = setupEnv()
        local p2 = env2.player
        p2:AddCollectible(Q3_A_ID, 0, true)
        p2:RemoveCollectible(Q3_A_ID)

        local renderedPositions = {}
        local origSprite = _G.Sprite
        _G.Sprite = setmetatable({}, {
            __call = function()
                local s = origSprite()
                local origRender = s.Render
                function s:Render(pos)
                    origRender(self, pos)
                    table.insert(renderedPositions, Vector(pos.X, pos.Y))
                end
                return s
            end,
        })

        T.SetRenderScrollOffset(Vector(25, 12))
        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_RENDER, p2.Variant, p2, Vector(40, 20))
        assert(#renderedPositions == 1, "Expected 1 Echo Core rendered")
        -- Expected: playerPos(320,280) + orbital(38, 0) + renderOffset(40, 20) - scrollOffset(25, 12) = (373, 288)
        assert(math.abs(renderedPositions[1].X - 373) < 1e-4 and math.abs(renderedPositions[1].Y - 288) < 1e-4,
            "Expected orbital at scrolled screenPos (373, 288), got " .. tostring(renderedPositions[1]))

        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_RENDER, p2.Variant, p2, Vector(40, 20))
        assert(#renderedPositions == 1, "Echo Core rendering must skip RENDER_WATER_REFLECT")
    end,

    test_wisp_removal_is_ignored_on_rep_plus = function()
        local env = setupEnv()
        local player = env.player

        -- REPENTOGON v1.1.1+ / Rep+ 4th arg isWisp == true must not imprint or grant Echo Cores
        T.FireCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, Q4_ID, player, Q4_ID, false, true)
        resetBaseStatsAndEval(player)

        local data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert((data.imprintCount or 0) == 0, "Wisp removal (isWisp=true) must not increment imprintCount")
        assert((data.echoCores or 0) == 0, "Wisp removal (isWisp=true) must not grant Echo Cores")
        assert(data.imprintedIds == nil or data.imprintedIds[tostring(Q4_ID)] == nil, "Wisp removal must not record ID")
        assert(player.Damage == 3.5 and player.MaxFireDelay == 10 and player.Luck == 0, "Wisp removal must not modify stats")

        -- Real passive removal (isWisp=false) must imprint normally
        T.FireCallback(ModCallbacks.MC_POST_TRIGGER_COLLECTIBLE_REMOVED, Q4_ID, player, Q4_ID, false, false)
        resetBaseStatsAndEval(player)

        data = env.SaveManager.GetRelicData(player, "t_isaac")
        assert(data.imprintCount == 1, "Non-wisp removal (isWisp=false) must imprint normally")
        assert(data.echoCores == 1, "Non-wisp Q4 removal must grant 1 Echo Core")
        assert(data.imprintedIds[tostring(Q4_ID)] == true, "Non-wisp Q4 removal must record string key")
    end,
}
