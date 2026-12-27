local T = require("tests.mock_isaac")

local function clearModules()
    package.loaded["scripts.items.normal.07_samson"] = nil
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
    local PillarsOfGaza = require("scripts.items.normal.07_samson")

    local mod = RegisterMod("ApexRelics", 1)
    Registry.ResolveItemIds()
    SaveManager.Init(mod)

    local ctx = {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    }
    PillarsOfGaza.Init(mod, ctx)

    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local opts = playerOpts or {}
    local player = T.CreatePlayer(playerType or PlayerType.PLAYER_SAMSON, opts)
    local relic = Registry.GetByKey("samson")
    assert(relic ~= nil and relic.itemId > 0, "Expected Registry entry for samson")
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
        Pillars = PillarsOfGaza,
        player = player,
        relic = relic,
    }
end

local function approxEqual(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-4)
end

local function firePlayerDamage(player, amount, flags, source, countdown)
    return T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, amount or 1, flags or 0, source, countdown or 0)
end

local function assertPlainSaveData(tbl)
    for k, v in pairs(tbl) do
        assert(type(k) == "string" or type(k) == "number", "Non-plain save key type: " .. type(k))
        local tv = type(v)
        assert(tv == "number" or tv == "string" or tv == "boolean",
            "Save data field '" .. tostring(k) .. "' must be plain primitive, got " .. tv)
    end
end

local function countStoneShards()
    local tears = Isaac.FindByType(EntityType.ENTITY_TEAR, TearVariant.STONE)
    local count = 0
    for _, t in ipairs(tears) do
        if t:GetData().ApexStoneShard == true then
            count = count + 1
        end
    end
    return count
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

return {
    test_pure_helpers_max_rage_and_breakable_grids = function()
        local env = setupEnv()
        local P = env.Pillars
        local p = env.player

        assert(P.GetMaxRage(nil) == 6, "nil player must default max rage to 6")
        assert(P.GetMaxRage(p) == 6, "Normal Samson max rage must be 6")
        p:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        assert(P.GetMaxRage(p) == 10, "Birthright Samson max rage must be 10")

        local breakable = {
            GridEntityType.GRID_ROCK,
            GridEntityType.GRID_ROCKT,
            GridEntityType.GRID_ROCK_ALT,
            GridEntityType.GRID_ROCK_ALT2,
            GridEntityType.GRID_ROCK_SS,
            GridEntityType.GRID_ROCK_GOLD,
            GridEntityType.GRID_ROCK_SPIKED,
            GridEntityType.GRID_POOP,
            GridEntityType.GRID_TNT,
        }
        for _, gType in ipairs(breakable) do
            assert(P.IsBreakableGrid(gType) == true, "Expected grid type " .. tostring(gType) .. " to be breakable")
        end

        local unbreakable = {
            GridEntityType.GRID_ROCKB,
            GridEntityType.GRID_WALL,
            GridEntityType.GRID_DOOR,
            GridEntityType.GRID_PIT,
            GridEntityType.GRID_TRAPDOOR,
            GridEntityType.GRID_STAIRS,
            GridEntityType.GRID_STATUE,
            GridEntityType.GRID_PILLAR,
            GridEntityType.GRID_SPIKES,
            GridEntityType.GRID_LOCK,
            GridEntityType.GRID_NULL,
            GridEntityType.GRID_DECORATION,
            GridEntityType.GRID_ROCK_BOMB,
        }
        for _, gType in ipairs(unbreakable) do
            assert(P.IsBreakableGrid(gType) == false, "Expected grid type " .. tostring(gType) .. " to NOT be breakable")
        end
        assert(P.IsBreakableGrid(nil) == false)
        assert(P.IsBreakableGrid("rock") == false)
    end,

    test_damage_taken_triggers_pillar_shockwave_without_recursion = function()
        local env = setupEnv({ damage = 4.0, position = Vector(200, 200) })
        local p = env.player
        local room = Game():GetRoom()
        local data = env.SaveManager.GetRelicData(p, "samson")

        -- Hostile projectiles (must be removed via Remove(), NOT Die())
        local dieCalled = false
        local proj1 = T.SpawnProjectile(Vector(250, 200), Vector(-5, 0), nil)
        proj1.Die = function()
            dieCalled = true
        end
        local proj2 = T.SpawnProjectile(Vector(560, 380), Vector(0, 0), nil) -- far across room (radius 9999)

        -- Friendly projectile must be spared
        local friendlyProj = T.SpawnProjectile(Vector(220, 200), Vector(0, 0), nil)
        friendlyProj:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        -- Nearby breakable grids (all 9 types within radius 260 of (200, 200))
        local breakablePlacements = {
            { idx = 33, gType = GridEntityType.GRID_ROCK },       -- (160, 200) dist 40
            { idx = 35, gType = GridEntityType.GRID_ROCKT },      -- (240, 200) dist 40
            { idx = 36, gType = GridEntityType.GRID_ROCK_ALT },   -- (280, 200) dist 80
            { idx = 37, gType = GridEntityType.GRID_ROCK_ALT2 },  -- (320, 200) dist 120
            { idx = 38, gType = GridEntityType.GRID_ROCK_SS },    -- (360, 200) dist 160
            { idx = 39, gType = GridEntityType.GRID_ROCK_GOLD },  -- (400, 200) dist 200
            { idx = 40, gType = GridEntityType.GRID_ROCK_SPIKED },-- (440, 200) dist 240
            { idx = 48, gType = GridEntityType.GRID_POOP },       -- (160, 240) dist 56.6
            { idx = 49, gType = GridEntityType.GRID_TNT },        -- (200, 240) dist 40
        }
        local breakableGrids = {}
        for _, entry in ipairs(breakablePlacements) do
            breakableGrids[#breakableGrids + 1] = T.SetGridEntity(entry.idx, entry.gType)
        end

        -- Far breakable rock (> 260 away) must be spared: idx 42 -> (520, 200), dist = 320
        local farRock = T.SetGridEntity(42, GridEntityType.GRID_ROCK)

        -- Unbreakable grids inside radius 260 (including indestructible metal block GRID_ROCKB) must be spared
        local protectedGrids = {
            T.SetGridEntity(34, GridEntityType.GRID_ROCKB),    -- (200, 200) dist 0
            T.SetGridEntity(18, GridEntityType.GRID_WALL),     -- (160, 160)
            T.SetGridEntity(19, GridEntityType.GRID_DOOR),     -- (200, 160)
            T.SetGridEntity(20, GridEntityType.GRID_PIT),      -- (240, 160)
            T.SetGridEntity(21, GridEntityType.GRID_TRAPDOOR), -- (280, 160)
        }

        -- Enemies: regular, boss, friendly
        local regular = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 200)
        local boss = T.AddEnemy(EntityType.ENTITY_MONSTRO, 0, Vector(500, 320), 500, { isBoss = true })
        local friendly = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 240), 200)
        friendly:AddEntityFlags(EntityFlag.FLAG_FRIENDLY)

        local hitCounts = {}
        env.mod:AddCallback(ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, ent)
            local key = env.Utils.GetEntityKey(ent)
            hitCounts[key] = (hitCounts[key] or 0) + 1
        end)

        -- DAMAGE_FAKE must NOT trigger shockwave or gain rage
        firePlayerDamage(p, 1, DamageFlag.DAMAGE_FAKE)
        assert(proj1:Exists() == true, "DAMAGE_FAKE must not clear projectiles")
        assert(regular.HitPoints == 200, "DAMAGE_FAKE must not damage enemies")
        assert((data.rageStacks or 0) == 0, "DAMAGE_FAKE must not increment rageStacks")

        -- Real hit triggers Pillar Shockwave
        local expectedShockDmg = p.Damage * 2.5 + 15.0 -- 25.0
        firePlayerDamage(p, 1, 0)

        assert(proj1:Exists() == false and proj1._removed == true, "Nearby enemy projectile must be removed")
        assert(proj2:Exists() == false and proj2._removed == true, "Room-wide enemy projectile must be removed")
        assert(dieCalled == false, "Shockwave must call proj:Remove(), NEVER proj:Die()")
        assert(friendlyProj:Exists() == true, "Friendly projectile must be spared")

        for i, g in ipairs(breakableGrids) do
            assert(g._destroyed == true and g._destroyedImmediate == true,
                "Breakable grid #" .. tostring(i) .. " within radius 260 must be destroyed with immediate=true")
        end
        assert(farRock._destroyed ~= true, "Rock beyond radius 260 must be spared")
        for i, g in ipairs(protectedGrids) do
            assert(g._destroyed ~= true, "Protected grid #" .. tostring(i) .. " (wall/door/pit/trapdoor) must be spared")
        end

        -- Review Focus #1: exact single hit per hostile enemy (no recursion)
        assert(hitCounts[env.Utils.GetEntityKey(regular)] == 1,
            "Regular enemy must take exactly 1 shockwave hit (no recursion), got " .. tostring(hitCounts[env.Utils.GetEntityKey(regular)]))
        assert(hitCounts[env.Utils.GetEntityKey(boss)] == 1,
            "Boss must take exactly 1 shockwave hit (no recursion), got " .. tostring(hitCounts[env.Utils.GetEntityKey(boss)]))
        assert(approxEqual(regular.HitPoints, 200 - expectedShockDmg),
            "Regular enemy HP mismatch: got " .. tostring(regular.HitPoints))
        assert(approxEqual(boss.HitPoints, 500 - expectedShockDmg),
            "Boss HP mismatch: got " .. tostring(boss.HitPoints))
        assert(friendly.HitPoints == 200, "Friendly NPC must not take shockwave damage")

        -- Stun rules: regular frozen 75f; boss slowed + confused 75f (NOT frozen)
        assert(regular._statusEffects ~= nil and regular._statusEffects.freeze ~= nil
            and regular._statusEffects.freeze.duration == 75,
            "Regular enemy must be frozen for 75 frames")
        assert(boss._statusEffects == nil or boss._statusEffects.freeze == nil,
            "Boss must NOT be frozen by Pillar Shockwave")
        assert(boss._statusEffects ~= nil and boss._statusEffects.slow ~= nil
            and boss._statusEffects.slow.duration == 75,
            "Boss must be slowed for 75 frames")
        assert(boss._statusEffects ~= nil and boss._statusEffects.confusion ~= nil
            and boss._statusEffects.confusion.duration == 75
            and boss._statusEffects.confusion.isIgnoreBosses == false,
            "Boss must be confused for 75 frames (isIgnoreBosses=false)")

        -- Rage cap: 6 normal, 10 with Birthright
        assert(data.rageStacks == 1, "Expected rageStacks == 1 after first real hit")
        for _ = 1, 8 do
            firePlayerDamage(p, 1, 0)
        end
        assert(data.rageStacks == 6, "Normal Samson rageStacks must cap at 6, got " .. tostring(data.rageStacks))

        p:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        for _ = 1, 6 do
            firePlayerDamage(p, 1, 0)
        end
        assert(data.rageStacks == 10, "Birthright Samson rageStacks must cap at 10, got " .. tostring(data.rageStacks))
        assertPlainSaveData(data)

        -- Render check: skips RENDER_WATER_REFLECT and applies scroll offset subtraction
        T.SetRenderMode(RenderMode.RENDER_WATER_REFLECT)
        assert(#captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end) == 0, "Shockwave visual must skip RENDER_WATER_REFLECT")

        T.SetRenderMode(RenderMode.RENDER_NORMAL)
        T.SetRenderScrollOffset(Vector(25, 10))
        local calls = captureRenderText(function()
            T.FireCallback(ModCallbacks.MC_POST_RENDER, nil)
        end)
        assert(#calls >= 1, "Expected shockwave pulse render call")
        assert(math.abs(calls[1].x - (200 - 25)) < 40, "Shockwave render X must subtract scroll offset")
        assert(math.abs(calls[1].y - (200 - 10)) < 40, "Shockwave render Y must subtract scroll offset")
    end,

    test_bloody_lust_spawns_airborne_stone_shards_that_never_resplit = function()
        local env = setupEnv({ damage = 6.0 })
        local p = env.player
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 10000)

        -- 0 effective rage: never splits
        for _ = 1, 20 do
            local tear = T.SpawnTear(Vector(400, 280), Vector(10, 0), p, { damage = 6.0 })
            foe:TakeDamage(6.0, 0, { Entity = tear }, 0)
        end
        assert(countStoneShards() == 0, "0 rage must never spawn stone shards")

        -- Bloody Lust effect stacks (without taking damage / rageStacks == 0) drive effective rage = 6 -> chance 0.84
        p:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BLOODY_LUST, false, 6)
        local parentTear = T.SpawnTear(Vector(400, 280), Vector(10, 0), p, { damage = 6.0 })
        local spawnedBefore = countStoneShards()
        for _ = 1, 20 do
            foe:TakeDamage(6.0, 0, { Entity = parentTear }, 0)
        end
        local shards = Isaac.FindByType(EntityType.ENTITY_TEAR, TearVariant.STONE)
        assert(#shards >= 2 and (#shards % 2) == 0,
            "Expected pairs of TearVariant.STONE shards at Bloody Lust 6, got " .. tostring(#shards))
        assert(countStoneShards() > spawnedBefore)

        local sampleShard = shards[1]
        assert(sampleShard.Variant == TearVariant.STONE, "Shard must use TearVariant.STONE")
        assert(approxEqual(sampleShard.Height, -23.75),
            "Stone shard must be airborne (Height == -23.75), got " .. tostring(sampleShard.Height))
        assert(approxEqual(sampleShard.FallingSpeed, 0),
            "Stone shard FallingSpeed must be 0, got " .. tostring(sampleShard.FallingSpeed))
        assert(approxEqual(sampleShard.CollisionDamage, 3.0),
            "Stone shard damage must be 0.50 * player.Damage (3.0), got " .. tostring(sampleShard.CollisionDamage))
        assert(sampleShard:GetData().ApexStoneShard == true,
            "Stone shard must be tagged ApexStoneShard = true")

        -- Birthright + Bloody Lust 10 raises effective rage to 10 (chance capped at 0.85)
        p:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        p:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BLOODY_LUST, false, 4)
        assert(p:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BLOODY_LUST) == 10)

        -- Review Focus #1: stone shards MUST NEVER recursively re-split even across 50 hits at max rage!
        local countBeforeShardHits = countStoneShards()
        for _ = 1, 50 do
            foe:TakeDamage(sampleShard.CollisionDamage, 0, { Entity = sampleShard }, 0)
        end
        assert(countStoneShards() == countBeforeShardHits,
            "ApexStoneShard tears must NEVER recursively re-split!")

        -- Also verify floor rageStacks alone (no Bloody Lust effect) triggers stone shards
        local env2 = setupEnv({ damage = 5.0 })
        local p2 = env2.player
        env2.SaveManager.GetRelicData(p2, "samson").rageStacks = 6
        local foe2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 10000)
        local t2 = T.SpawnTear(Vector(400, 280), Vector(10, 0), p2, { damage = 5.0 })
        for _ = 1, 20 do
            foe2:TakeDamage(5.0, 0, { Entity = t2 }, 0)
        end
        assert(countStoneShards() >= 2, "Floor rageStacks alone must spawn stone shards")
    end,

    test_full_rage_room_entry_stamps_armor_break_and_amplifies_damage = function()
        local env = setupEnv({ damage = 5.0 })
        local p = env.player
        local room = Game():GetRoom()
        local data = env.SaveManager.GetRelicData(p, "samson")

        -- Below cap (rageStacks = 5, max = 6): NO Armor Break
        data.rageStacks = 5
        room:SetClear(false)
        local e1 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        e1:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(e1.HitPoints, 180), "Below full rage must deal 1.0x damage, got HP=" .. tostring(e1.HitPoints))

        -- Full rage (6) in CLEARED room: NO Armor Break
        data.rageStacks = 6
        room:SetClear(true)
        local eCleared = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        eCleared:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(eCleared.HitPoints, 180), "Cleared room must NOT stamp Armor Break")

        -- Full rage (6) in UNCLEARED combat room: stamps ALL enemies present on entry -> 1.5x incoming damage
        room:SetClear(false)
        local e2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        local e3 = T.AddEnemy(EntityType.ENTITY_CLOTTY, 0, Vector(460, 300), 200)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)

        -- Enemy spawned AFTER entry must NOT be stamped
        local lateEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(480, 260), 200)

        -- Sourceless hit amplifies by 1.5x (20 -> 30) with no recursion
        e2:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(e2.HitPoints, 170), "Armor-Broken enemy must take 1.5x damage (200->170), got " .. tostring(e2.HitPoints))

        -- Stone shard hit on Armor-Broken enemy also amplifies by 1.5x (10 -> 15) without splitting
        local shard = T.SpawnTear(Vector(450, 300), Vector(10, 0), p, { variant = TearVariant.STONE, damage = 10 })
        shard:GetData().ApexStoneShard = true
        e3:TakeDamage(10, 0, { Entity = shard }, 0)
        assert(approxEqual(e3.HitPoints, 185), "Armor-Broken enemy hit by stone shard must take 1.5x (200->185), got " .. tostring(e3.HitPoints))

        -- Late enemy takes normal 1.0x
        lateEnemy:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(lateEnemy.HitPoints, 180), "Enemy spawned after room entry must take 1.0x damage")

        -- Birthright raises threshold to 10: entering at 6 does NOT stamp, entering at 10 DOES stamp
        p:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        T.ClearRoomEntities()
        local bNotFull = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        data.rageStacks = 6
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        bNotFull:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(bNotFull.HitPoints, 180), "Birthright Samson at 6/10 rage must NOT stamp Armor Break")

        T.ClearRoomEntities()
        local bFull = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        data.rageStacks = 10
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        bFull:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(bFull.HitPoints, 170), "Birthright Samson at 10/10 rage must stamp Armor Break (1.5x)")

        -- Real-engine startup order: MC_POST_NEW_ROOM BEFORE MC_POST_GAME_STARTED(true)
        -- Case A: already stamped on MC_POST_NEW_ROOM -> preserved across MC_POST_GAME_STARTED(true)
        T.ClearRoomEntities()
        local eStartupA = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        data.rageStacks = 10
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        eStartupA:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(eStartupA.HitPoints, 170),
            "MC_POST_GAME_STARTED(true) must NOT wipe armor-break state established on MC_POST_NEW_ROOM")

        -- Case B: save loaded on MC_POST_GAME_STARTED(true) raises rage from 0 -> 10 after MC_POST_NEW_ROOM
        T.ClearRoomEntities()
        data.rageStacks = 10
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        data.rageStacks = 0
        local eStartupB = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 200)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        eStartupB:TakeDamage(20, 0, nil, 0)
        assert(approxEqual(eStartupB.HitPoints, 170),
            "MC_POST_GAME_STARTED(true) restoring full rage must stamp room enemies")
    end,

    test_new_floor_banks_half_rage_into_perm_damage_and_syncs_reload_rollback = function()
        local env = setupEnv({ damage = 3.5 })
        local p = env.player
        local data = env.SaveManager.GetRelicData(p, "samson")

        local dmgEvals = 0
        env.mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
            if player == p and flag == CacheFlag.CACHE_DAMAGE then
                dmgEvals = dmgEvals + 1
            end
        end)

        -- Bank 6 rage stacks -> +2.10 permanent damage, reset rageStacks to 0
        data.rageStacks = 6
        p.Damage = 3.5
        dmgEvals = 0
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        assert(approxEqual(data.permRageDmg, 2.10), "Expected permRageDmg == 2.10 (6 * 0.35), got " .. tostring(data.permRageDmg))
        assert(data.rageStacks == 0, "Expected rageStacks reset to 0 on MC_POST_NEW_LEVEL")
        assert(dmgEvals == 1, "MC_POST_NEW_LEVEL must trigger CACHE_DAMAGE evaluation")
        assert(approxEqual(p.Damage, 5.60), "Expected player.Damage 3.5 + 2.10 = 5.60, got " .. tostring(p.Damage))
        assertPlainSaveData(data)

        -- Save Glowing Hourglass snapshot at permRageDmg = 2.10
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)

        -- Compound a second floor with Birthright (10 * 0.35 = +3.50 -> total 5.60)
        p:AddCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT, 0, true)
        data.rageStacks = 10
        p.Damage = 3.5
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        assert(approxEqual(data.permRageDmg, 5.60), "Expected compounded permRageDmg == 5.60, got " .. tostring(data.permRageDmg))
        assert(data.rageStacks == 0)
        assert(approxEqual(p.Damage, 9.10), "Expected player.Damage 3.5 + 5.60 = 9.10, got " .. tostring(p.Damage))

        -- Glowing Hourglass rollback: 5.60 -> 2.10 -> MC_POST_PEFFECT_UPDATE syncs CACHE_DAMAGE once
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(approxEqual(env.SaveManager.GetRelicData(p, "samson").permRageDmg, 2.10))
        p.Damage = 3.5
        dmgEvals = 0
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(dmgEvals == 1, "Hourglass rollback must sync CACHE_DAMAGE once, got " .. tostring(dmgEvals))
        assert(approxEqual(p.Damage, 5.60), "Rollback must restore +2.10 damage, got " .. tostring(p.Damage))

        -- Steady frame does NOT spam CACHE_DAMAGE
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(dmgEvals == 1, "Steady frame must NOT spam CACHE_DAMAGE evaluations")

        -- Save & Continue preserves permRageDmg and syncs CACHE_DAMAGE on next peffect update
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        p.Damage = 3.5
        dmgEvals = 0
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, p)
        assert(dmgEvals == 1, "Save & Continue must sync CACHE_DAMAGE once, got " .. tostring(dmgEvals))
        assert(approxEqual(p.Damage, 5.60), "Save & Continue must restore +2.10 damage, got " .. tostring(p.Damage))

        -- Fresh run resets permRageDmg and rageStacks
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local fresh = env.SaveManager.GetRelicData(p, "samson")
        assert((fresh.permRageDmg or 0) == 0, "Fresh run must reset permRageDmg")
        assert((fresh.rageStacks or 0) == 0, "Fresh run must reset rageStacks")
    end,

    test_non_holder_loss_of_relic_idempotent_init_and_guard_reset_on_error = function()
        local env = setupEnv({ damage = 4.0 }, true) -- skipRelic
        local p = env.player
        local room = Game():GetRoom()
        local data = env.SaveManager.GetRelicData(p, "samson")

        local proj = T.SpawnProjectile(Vector(350, 280), Vector(0, 0), nil)
        local rock = T.SetGridEntity(34, GridEntityType.GRID_ROCK)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 280), 200)

        -- Non-holder taking damage does nothing
        firePlayerDamage(p, 1, 0)
        assert(proj:Exists() == true, "Non-holder must not clear projectiles")
        assert(rock._destroyed ~= true, "Non-holder must not break rocks")
        assert(foe.HitPoints == 200, "Non-holder must not deal shockwave damage")
        assert((data.rageStacks or 0) == 0, "Non-holder must not gain rage")

        -- Non-holder tear never splits
        p:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BLOODY_LUST, false, 6)
        local tear = T.SpawnTear(Vector(380, 280), Vector(10, 0), p, { damage = 4.0 })
        for _ = 1, 15 do
            foe:TakeDamage(4.0, 0, { Entity = tear }, 0)
        end
        assert(countStoneShards() == 0, "Non-holder must not spawn stone shards")

        -- Non-holder new level banks nothing
        data.rageStacks = 4
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL, nil)
        assert((data.permRageDmg or 0) == 0, "Non-holder must not bank permRageDmg")
        data.rageStacks = 0

        -- Equip relic + double Init idempotency
        p:AddCollectible(env.relic.itemId, 0, true)
        env.Pillars.Init(env.mod, env.ctx)
        env.Pillars.Init(env.mod, env.ctx)

        firePlayerDamage(p, 1, 0)
        assert(data.rageStacks == 1, "Idempotent Init must increment rageStacks once per hit, got " .. tostring(data.rageStacks))

        -- Remove relic -> stops shockwave and drops CACHE_DAMAGE bonus
        data.permRageDmg = 2.10
        p:RemoveCollectible(env.relic.itemId)
        p.Damage = 4.0
        p:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        p:EvaluateItems()
        assert(approxEqual(p.Damage, 4.0), "Losing relic must remove permRageDmg bonus")

        local foe2 = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 280), 200)
        firePlayerDamage(p, 1, 0)
        assert(foe2.HitPoints == 200, "Losing relic must disable shockwave")

        -- Guard reset after pcall error in shockwave; Armor-Break amplifies in-place without nested TakeDamage
        p:AddCollectible(env.relic.itemId, 0, true)
        data.rageStacks = 6
        room:SetClear(false)
        local boomEnemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(450, 280), 300)
        local origTakeDamage = boomEnemy.TakeDamage
        local throwOnCall = 1
        local callCount = 0
        boomEnemy.TakeDamage = function(self, ...)
            callCount = callCount + 1
            if throwOnCall ~= nil and callCount == throwOnCall then
                throwOnCall = nil
                error("simulated callback error")
            end
            return origTakeDamage(self, ...)
        end

        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM, nil)
        -- Shockwave catches error via pcall and resets inShockwave
        firePlayerDamage(p, 1, 0)
        assert(throwOnCall == nil, "Expected shockwave TakeDamage to trigger simulated throw")

        -- Armor-Break amplifies in-place with exactly 1 TakeDamage call (no nested call)
        callCount = 0
        local hpBefore = boomEnemy.HitPoints
        boomEnemy:TakeDamage(20, 0, nil, 0)
        assert(callCount == 1, "Armor-Break must NOT invoke nested TakeDamage, got " .. tostring(callCount))
        assert(approxEqual(boomEnemy.HitPoints, hpBefore - 30),
            "Armor-Break must amplify damage by 1.5x in-place")

        -- Later callback returning false cancels the amplified outer hit (zero damage lands)
        local cancelHit = true
        env.mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent)
            if ent == boomEnemy and cancelHit then
                return false
            end
            return nil
        end)
        local hpBeforeCancel = boomEnemy.HitPoints
        assert(boomEnemy:TakeDamage(20, 0, nil, 0) == false, "Later cancel must stop Armor-Break amplified hit")
        assert(approxEqual(boomEnemy.HitPoints, hpBeforeCancel), "Cancelled Armor-Break hit must deal 0 damage")
        cancelHit = false

        local hpBeforeShock = boomEnemy.HitPoints
        firePlayerDamage(p, 1, 0)
        assert(approxEqual(boomEnemy.HitPoints, hpBeforeShock - (p.Damage * 2.5 + 15.0)),
            "inShockwave guard must reset after pcall error so shockwave still works")
    end,
}
