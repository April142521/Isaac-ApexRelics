local T = require("tests.mock_isaac")

local ALL_ITEM_NAMES = {
    "Genesis Die",
    "Chalice of Overflow",
    "Loaded Signet",
    "Thirty Pieces",
    "Crown of Asphyxia",
    "Core of the Forbidden",
    "Pillars of Gaza",
    "Wings of Gehenna",
    "Shroud of Rebirth",
    "Prime Seed",
    "Lantern of the Beyond",
    "Primeval Womb",
    "Midas Vault",
    "Singularity Core",
    "Marrow Resonance",
    "Codex of Seraphim",
    "Twinbound Knot",
    "Echoing Chest",
    "Ardour's Embrace",
    "Philosopher's Crucible",
    "Nightfall Verdict",
    "Elemental Cesspool",
    "Crimson Brood",
    "Berserker's Jawbone",
    "Covenant of Hemoptysis",
    "Hourglass of Duality",
    "Glitch Kernel",
    "Shattered Sanctity",
    "Umbilical Scourge",
    "Sovereign Black Card",
    "Plague of the Abyss",
    "Meteoric Ossuary",
    "Seal of Solomon",
    "Chains of Reckoning",
}

return {
    ["switches cleanly between 1.0.12e and repentance_plus profiles"] = function()
        T.Reset("1.0.12e")
        assert(REPENTOGON == true)
        assert(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD ~= nil)
        assert(ModCallbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING == nil)
        assert(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING == nil)

        T.Reset("repentance_plus")
        assert(REPENTOGON == true)
        assert(ModCallbacks.MC_TRY_ADD_TO_BAG_OF_CRAFTING ~= nil)
        assert(ModCallbacks.MC_POST_ADD_TO_BAG_OF_CRAFTING ~= nil)

        T.SetRepentogonEnabled(false)
        assert(REPENTOGON == nil)
        T.SetRepentogonEnabled(true)
        assert(REPENTOGON == true)
    end,

    ["resolves all 34 custom passive item IDs from content/items.xml"] = function()
        T.Reset("1.0.12e")
        assert(Isaac.GetItemIdByName("Genesis Die") > 0)
        assert(Isaac.GetItemIdByName("Chains of Reckoning") > 0)
        assert(Isaac.GetGiantBookIdByName("ApexRelicAwaken") > 0)
        assert(Isaac.GetSoundIdByName("ApexRelicAwakenSfx") > 0)
        assert(Isaac.GetSoundIdByName("ApexAltarPaySfx") > 0)

        assert(ItemConfig.TAG_QUEST == (1 << 15), "ItemConfig.TAG_QUEST must equal 1 << 15")
        local seen = {}
        local itemConfig = Isaac.GetItemConfig()
        for _, name in ipairs(ALL_ITEM_NAMES) do
            local id = Isaac.GetItemIdByName(name)
            assert(type(id) == "number" and id > 0, "Missing item ID for: " .. name)
            assert(not seen[id], "Duplicate item ID " .. tostring(id) .. " for: " .. name)
            local cfg = itemConfig:GetCollectible(id)
            assert(cfg ~= nil, "Missing ItemConfig entry for: " .. name)
            assert((cfg.Tags & ItemConfig.TAG_QUEST) ~= 0, "Missing TAG_QUEST bit for: " .. name)
            assert(cfg:HasTags(ItemConfig.TAG_QUEST), "HasTags(TAG_QUEST) failed for: " .. name)
            seen[id] = name
        end
    end,

    ["defines all 34 PlayerType constants, sub-forms, and ItemPoolType constants"] = function()
        T.Reset("1.0.12e")
        local requiredPlayers = {
            "PLAYER_ISAAC", "PLAYER_MAGDALENE", "PLAYER_CAIN", "PLAYER_JUDAS",
            "PLAYER_BLUEBABY", "PLAYER_EVE", "PLAYER_SAMSON", "PLAYER_AZAZEL",
            "PLAYER_LAZARUS", "PLAYER_EDEN", "PLAYER_THELOST", "PLAYER_LILITH",
            "PLAYER_KEEPER", "PLAYER_APOLLYON", "PLAYER_THEFORGOTTEN",
            "PLAYER_BETHANY", "PLAYER_JACOB",
            "PLAYER_ISAAC_B", "PLAYER_MAGDALENE_B", "PLAYER_CAIN_B", "PLAYER_JUDAS_B",
            "PLAYER_BLUEBABY_B", "PLAYER_EVE_B", "PLAYER_SAMSON_B", "PLAYER_AZAZEL_B",
            "PLAYER_LAZARUS_B", "PLAYER_EDEN_B", "PLAYER_THELOST_B", "PLAYER_LILITH_B",
            "PLAYER_KEEPER_B", "PLAYER_APOLLYON_B", "PLAYER_THEFORGOTTEN_B",
            "PLAYER_BETHANY_B", "PLAYER_JACOB_B",
            "PLAYER_LAZARUS2", "PLAYER_BLACKJUDAS", "PLAYER_THESOUL",
            "PLAYER_ESAU", "PLAYER_LAZARUS2_B", "PLAYER_THESOUL_B",
        }
        for _, key in ipairs(requiredPlayers) do
            assert(type(PlayerType[key]) == "number", "Missing PlayerType." .. key)
        end

        local requiredPools = {
            "POOL_TREASURE", "POOL_SHOP", "POOL_BOSS", "POOL_DEVIL",
            "POOL_ANGEL", "POOL_SECRET", "POOL_LIBRARY", "POOL_CURSE",
            "POOL_PLANETARIUM", "POOL_ULTRA_SECRET",
            "POOL_GREED_TREASURE", "POOL_GREED_SHOP",
        }
        for _, key in ipairs(requiredPools) do
            assert(type(ItemPoolType[key]) == "number", "Missing ItemPoolType." .. key)
        end
    end,

    ["supports core simulation helpers and RegisterMod callbacks"] = function()
        T.Reset("1.0.12e")
        local mod = RegisterMod("ApexRelicsTest", 1)
        local seenPlayer = nil
        mod:AddCallback(ModCallbacks.MC_POST_PLAYER_INIT, function(_, p)
            seenPlayer = p
        end)

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        T.FireCallback(ModCallbacks.MC_POST_PLAYER_INIT, nil, player)
        assert(seenPlayer == player)

        local pickup = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, Isaac.GetItemIdByName("Genesis Die"), Vector(100, 120))
        assert(pickup.Variant == PickupVariant.PICKUP_COLLECTIBLE)
        assert(pickup.Position.X == 100 and pickup.Position.Y == 120)

        local enemy = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(200, 200), 20)
        assert(enemy.Type == EntityType.ENTITY_GAPER and enemy.HitPoints == 20)

        local v = Vector(3, 4)
        assert(math.abs(v:Length() - 5) < 0.0001)
        local c = Color(1, 0.5, 0.25, 1)
        assert(c.R == 1 and c.G == 0.5 and c.B == 0.25 and c.A == 1)
        local rng = RNG()
        rng:SetSeed(12345, 35)
        for _ = 1, 20 do
            local r = rng:RandomFloat()
            assert(r >= 0 and r < 1, "RNG:RandomFloat out of range: " .. tostring(r))
            local ri = rng:RandomInt(10)
            assert(ri >= 0 and ri < 10, "RNG:RandomInt out of range: " .. tostring(ri))
        end
        assert(TearFlags.TEAR_GREED_COIN ~= 0, "TearFlags.TEAR_GREED_COIN must be non-zero in fengari")
        assert((TearFlags.TEAR_GREED_COIN & TearFlags.TEAR_SHIELDED) == 0)
        local sfx = SFXManager()
        sfx:Play(Isaac.GetSoundIdByName("ApexRelicAwakenSfx"))
        local spr = Sprite()
        spr:Load("gfx/effects/apex_q5_aura.anm2", true)
        spr:Play("Idle", true)
        ItemOverlay.Show(Isaac.GetGiantBookIdByName("ApexRelicAwaken"))
        assert(#ItemOverlay._shown == 1)

        -- EvaluateItems: no-op when _pendingCache == 0; dispatches per bit to all listeners otherwise.
        local cacheEvents = {}
        mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, p, flag)
            table.insert(cacheEvents, { listener = "a", player = p, flag = flag })
            return true -- non-nil must not suppress subsequent MC_EVALUATE_CACHE listeners
        end)
        mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, p, flag)
            table.insert(cacheEvents, { listener = "b", player = p, flag = flag })
        end, CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        assert(#cacheEvents == 0, "EvaluateItems with _pendingCache == 0 must not fire MC_EVALUATE_CACHE")

        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
        assert(player._pendingCache == 0, "EvaluateItems must clear _pendingCache")
        assert(#cacheEvents == 3, "Expected 3 cache events (a:DMG, b:DMG, a:SPD), got " .. tostring(#cacheEvents))
        assert(cacheEvents[1].listener == "a" and cacheEvents[1].flag == CacheFlag.CACHE_DAMAGE)
        assert(cacheEvents[2].listener == "b" and cacheEvents[2].flag == CacheFlag.CACHE_DAMAGE)
        assert(cacheEvents[3].listener == "a" and cacheEvents[3].flag == CacheFlag.CACHE_SPEED)

        -- Calling EvaluateItems again with cleared _pendingCache must be a no-op.
        player:EvaluateItems()
        assert(#cacheEvents == 3)
    end,
}
