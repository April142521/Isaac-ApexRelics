local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-3)
end

local function setupTwins()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("JacobEsauRelicTest", 1)
    local Compat = loadFresh("scripts.core.compat")
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local TwinboundKnot = loadFresh("scripts.items.normal.17_jacob_esau")
    TwinboundKnot.Init(mod, {
        Compat = Compat,
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    return mod, Compat, Registry, SaveManager, Utils, TwinboundKnot
end

local function createTwinPair(jacobOpts, esauOpts)
    jacobOpts = jacobOpts or {}
    esauOpts = esauOpts or {}
    jacobOpts.controllerIndex = jacobOpts.controllerIndex or 0
    esauOpts.controllerIndex = esauOpts.controllerIndex or 0
    local jacob = T.CreatePlayer(PlayerType.PLAYER_JACOB, jacobOpts)
    local esau = T.CreatePlayer(PlayerType.PLAYER_ESAU, esauOpts)
    jacob:SetOtherTwin(esau)
    jacob:SetMainTwin(jacob)
    esau:SetOtherTwin(jacob)
    esau:SetMainTwin(jacob)
    return jacob, esau
end

return {
    test_pickup_auto_mirrors_to_other_twin_without_recursion = function()
        local _, _, Registry = setupTwins()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local jacob, esau = createTwinPair()
        local def = Registry.GetByKey("jacob_esau")

        jacob:AddCollectible(def.itemId, 0, true)
        assert(jacob:GetCollectibleNum(def.itemId, true, true) == 1)
        assert(esau:GetCollectibleNum(def.itemId, true, true) == 1,
            "Picking up Twinbound Knot on Jacob must auto-mirror 1 copy to Esau")
    end,

    test_searing_bond_chain_damages_and_burns_enemies_on_segment_only = function()
        local _, _, Registry, _, _, TwinboundKnot = setupTwins()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        -- Pure geometry helper checks
        assert(approxEqual(TwinboundKnot.PointToSegmentDistance(Vector(250, 280), Vector(200, 280), Vector(400, 280)), 0))
        assert(approxEqual(TwinboundKnot.PointToSegmentDistance(Vector(250, 300), Vector(200, 280), Vector(400, 280)), 20))
        assert(approxEqual(TwinboundKnot.PointToSegmentDistance(Vector(200, 290), Vector(200, 280), Vector(200, 280)), 10))

        local jacob, esau = createTwinPair(
            { position = Vector(200, 280), damage = 4.0 },
            { position = Vector(400, 280), damage = 6.0 }
        )
        jacob:AddCollectible(Registry.GetByKey("jacob_esau").itemId, 0, true)

        local onLine = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 290), 50) -- dist 10 <= 26
        local offLine = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(300, 360), 50) -- dist 80 > 26

        T.AdvanceFrames(6)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, jacob)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, esau)

        -- Combined damage = (4.0 + 6.0) * 0.45 = 4.5, applied once per twin pair per 6 frames
        assert(approxEqual(onLine.HitPoints, 50 - 4.5),
            "Enemy on chain segment must take (jacob+esau)*0.45 damage once, got HP=" .. tostring(onLine.HitPoints))
        assert(onLine:HasEntityFlags(EntityFlag.FLAG_BURN), "Chain must inflict burn")
        assert(offLine.HitPoints == 50, "Distant enemy must take 0 chain damage")
    end,

    test_underdog_equalization_lifts_weaker_twin_without_ping_pong_or_inflating_stronger_twin = function()
        local _, _, Registry, _, Utils = setupTwins()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        -- Jacob: Dmg 3.5, TPS ~2.727 (MaxFireDelay 10.0)
        -- Esau:  Dmg 9.5, TPS ~5.727 (MaxFireDelay = 30/5.727 - 1 ≈ 4.238)
        local esauDelay = (30.0 / 5.7272727) - 1.0
        local jacob, esau = createTwinPair(
            { damage = 3.5, maxFireDelay = 10.0 },
            { damage = 9.5, maxFireDelay = esauDelay }
        )
        jacob:AddCollectible(Registry.GetByKey("jacob_esau").itemId, 0, true)

        -- Repeated cache evaluations must converge immediately with zero ping-pong drift
        for _ = 1, 5 do
            esau.Damage = 9.5
            esau.MaxFireDelay = esauDelay
            esau:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
            esau:EvaluateItems()

            jacob.Damage = 3.5
            jacob.MaxFireDelay = 10.0
            jacob:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
            jacob:EvaluateItems()
        end

        assert(approxEqual(esau.Damage, 9.5, 1e-3), "Stronger twin Esau damage must stay 9.5, got " .. tostring(esau.Damage))
        assert(approxEqual(jacob.Damage, 6.5, 1e-3), "Weaker twin Jacob damage must lift halfway to 6.5, got " .. tostring(jacob.Damage))

        local refJacob = { MaxFireDelay = 10.0 }
        local expectedTpsDelta = (5.7272727 - (30.0 / 11.0)) * 0.50
        Utils.AddFlatTears(refJacob, expectedTpsDelta)
        assert(approxEqual(jacob.MaxFireDelay, refJacob.MaxFireDelay, 1e-2),
            "Weaker twin Jacob MaxFireDelay mismatch: expected " .. refJacob.MaxFireDelay .. ", got " .. tostring(jacob.MaxFireDelay))
        assert(approxEqual(esau.MaxFireDelay, esauDelay, 1e-3), "Stronger twin Esau fire delay must not inflate")

        -- Regression: clamped MaxFireDelay (-0.75) OR downstream cache modifier must NOT cause 60-FPS EvaluateItems() loop!
        local mod2 = RegisterMod("PostHookModifier", 1)
        mod2:AddPriorityCallback(ModCallbacks.MC_EVALUATE_CACHE, CallbackPriority.LATE, function(_, p, flag)
            if p == jacob and flag == CacheFlag.CACHE_DAMAGE then
                p.Damage = p.Damage * 1.25
            end
        end)
        local evalCount = 0
        local origEval = jacob.EvaluateItems
        jacob.EvaluateItems = function(self)
            evalCount = evalCount + 1
            return origEval(self)
        end
        esau.MaxFireDelay = -0.75
        jacob.MaxFireDelay = -0.75
        jacob.Damage = 3.5
        esau:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        esau:EvaluateItems()
        jacob:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
        jacob:EvaluateItems()
        evalCount = 0

        for _ = 1, 10 do
            T.AdvanceFrames(1)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, jacob)
            T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, esau)
        end
        assert(evalCount == 0, "Converged twins at -0.75 clamp + downstream modifier must trigger 0 EvaluateItems() calls, got " .. tostring(evalCount))
    end,

    test_tear_flag_sharing_and_twin_hit_retaliation_echo_without_infinite_recursion = function()
        local _, _, Registry = setupTwins()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local jacob, esau = createTwinPair(
            { position = Vector(260, 280), damage = 5.0 },
            { position = Vector(320, 280), damage = 7.0 }
        )
        local def = Registry.GetByKey("jacob_esau")
        jacob:AddCollectible(def.itemId, 0, true)

        -- Give Jacob HOMING+POISON and force RNG roll < 0.50 on Esau
        jacob.TearFlags = TearFlags.TEAR_HOMING | TearFlags.TEAR_POISON
        esau._itemRngs[def.itemId] = {
            RandomFloat = function() return 0.10 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
        }

        -- Normal tear from Esau inherits Jacob's TearFlags on 50% roll
        local t1 = T.SpawnTear(esau.Position, Vector(10, 0), esau, { damage = 7.0 })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t1)
        assert(t1:HasTearFlags(TearFlags.TEAR_HOMING) and t1:HasTearFlags(TearFlags.TEAR_POISON),
            "Esau tear must share Jacob's TearFlags on 50% roll")

        -- Cancelled hit (Holy Mantle / pre-damage cancel) must NOT grant retaliation i-frames or double volley
        local cancelMod = RegisterMod("CancelTwinHit", 1)
        local blockHit = true
        cancelMod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.EARLY, function(_, ent)
            if blockHit and ent == jacob then return false end
        end)
        T.AdvanceFrames(10)
        jacob:TakeDamage(1, 0, nil, 0)
        assert(esau:GetDamageCooldown() == 0, "Cancelled hit on Jacob must NOT grant Esau retaliation i-frames")
        blockHit = false

        -- Real uncancelled hit on Jacob grants Esau 90f invincibility and activates 90f double counter-volley
        jacob:TakeDamage(1, 0, nil, 0)
        assert(esau:GetDamageCooldown() >= 90, "Expected Esau to receive 90f invincibility on Jacob hit")

        -- Firing a tear during retaliation spawns strictly 1 airborne ApexTwinEcho tear
        local before = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        local t2 = T.SpawnTear(esau.Position, Vector(10, 0), esau, { damage = 7.0, variant = TearVariant.BLOOD })
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, t2)
        local after = Isaac.FindByType(EntityType.ENTITY_TEAR)
        assert(#after - before == 2, "Expected original tear + strictly 1 echo tear, got delta=" .. tostring(#after - before))

        local echo = after[#after]
        assert(echo ~= t2)
        assert(echo.Height == -23.75, "Echo tear must be airborne (Height == -23.75)")
        assert(echo:GetData().ApexTwinEcho == true, "Echo tear must be tagged ApexTwinEcho = true")
        assert(echo:HasTearFlags(TearFlags.TEAR_HOMING), "Echo tear must carry parent tear flags")

        -- Re-feeding echo tear into MC_POST_FIRE_TEAR must NOT spawn another echo (anti-recursion guard)
        local countBeforeRe = #Isaac.FindByType(EntityType.ENTITY_TEAR)
        T.FireCallback(ModCallbacks.MC_POST_FIRE_TEAR, nil, echo)
        assert(#Isaac.FindByType(EntityType.ENTITY_TEAR) == countBeforeRe,
            "ApexTwinEcho tear must never recursively spawn further echoes")
    end,
}
