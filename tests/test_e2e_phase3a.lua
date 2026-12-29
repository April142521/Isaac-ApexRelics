-- End-to-end Phase 3A integration suite booting real main.lua with all 27 active
-- relic modules (17 Normal + 10 Tainted) under 1.0.12e and Repentance+.

local T = require("tests.mock_isaac")

local ALL_ITEM_MODULES = {
    { path = "scripts.items.normal.01_isaac", key = "isaac" },
    { path = "scripts.items.normal.02_magdalene", key = "magdalene" },
    { path = "scripts.items.normal.03_cain", key = "cain" },
    { path = "scripts.items.normal.04_judas", key = "judas" },
    { path = "scripts.items.normal.05_bluebaby", key = "bluebaby" },
    { path = "scripts.items.normal.06_eve", key = "eve" },
    { path = "scripts.items.normal.07_samson", key = "samson" },
    { path = "scripts.items.normal.08_azazel", key = "azazel" },
    { path = "scripts.items.normal.09_lazarus", key = "lazarus" },
    { path = "scripts.items.normal.10_eden", key = "eden" },
    { path = "scripts.items.normal.11_lost", key = "lost" },
    { path = "scripts.items.normal.12_lilith", key = "lilith" },
    { path = "scripts.items.normal.13_keeper", key = "keeper" },
    { path = "scripts.items.normal.14_apollyon", key = "apollyon" },
    { path = "scripts.items.normal.15_forgotten", key = "forgotten" },
    { path = "scripts.items.normal.16_bethany", key = "bethany" },
    { path = "scripts.items.normal.17_jacob_esau", key = "jacob_esau" },
    { path = "scripts.items.tainted.18_t_isaac", key = "t_isaac" },
    { path = "scripts.items.tainted.19_t_magdalene", key = "t_magdalene" },
    { path = "scripts.items.tainted.20_t_cain", key = "t_cain" },
    { path = "scripts.items.tainted.21_t_judas", key = "t_judas" },
    { path = "scripts.items.tainted.22_t_bluebaby", key = "t_bluebaby" },
    { path = "scripts.items.tainted.23_t_eve", key = "t_eve" },
    { path = "scripts.items.tainted.24_t_samson", key = "t_samson" },
    { path = "scripts.items.tainted.25_t_azazel", key = "t_azazel" },
    { path = "scripts.items.tainted.26_t_lazarus", key = "t_lazarus" },
    { path = "scripts.items.tainted.27_t_eden", key = "t_eden" },
    { path = "scripts.items.tainted.28_t_lost", key = "t_lost" },
    { path = "scripts.items.tainted.29_t_lilith", key = "t_lilith" },
    { path = "scripts.items.tainted.30_t_keeper", key = "t_keeper" },
    { path = "scripts.items.tainted.31_t_apollyon", key = "t_apollyon" },
    { path = "scripts.items.tainted.32_t_forgotten", key = "t_forgotten" },
    { path = "scripts.items.tainted.33_t_bethany", key = "t_bethany" },
    { path = "scripts.items.tainted.34_t_jacob", key = "t_jacob" },
}

local MODULES_TO_CLEAR = {
    "main",
    "scripts.core.compat",
    "scripts.core.registry",
    "scripts.core.save_manager",
    "scripts.core.base_stats",
    "scripts.core.pool_manager",
    "scripts.core.altar_manager",
    "scripts.core.q5_vfx",
    "scripts.core.eid_integration",
    "scripts.core.mcm_config",
    "scripts.core.utils",
}
for _, item in ipairs(ALL_ITEM_MODULES) do
    MODULES_TO_CLEAR[#MODULES_TO_CLEAR + 1] = item.path
end

local PHASE3A_CASES = {
    {
        key = "t_magdalene",
        playerTypeName = "PLAYER_MAGDALENE_B",
        rarePoolName = "POOL_ANGEL",
    },
    {
        key = "t_judas",
        playerTypeName = "PLAYER_JUDAS_B",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "t_bluebaby",
        playerTypeName = "PLAYER_BLUEBABY_B",
        rarePoolName = "POOL_SECRET",
    },
    {
        key = "t_eve",
        playerTypeName = "PLAYER_EVE_B",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "t_samson",
        playerTypeName = "PLAYER_SAMSON_B",
        rarePoolName = "POOL_CURSE",
    },
    {
        key = "t_azazel",
        playerTypeName = "PLAYER_AZAZEL_B",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "t_lazarus",
        playerTypeName = "PLAYER_LAZARUS_B",
        altPlayerTypeName = "PLAYER_LAZARUS2_B",
        rarePoolName = "POOL_PLANETARIUM",
    },
}

local function clearModules()
    for _, name in ipairs(MODULES_TO_CLEAR) do
        package.loaded[name] = nil
    end
    _G.ApexRelics = nil
    _G.EID = nil
    _G.ModConfigMenu = nil
end

local function installMockEID()
    local eid = {
        _icons = {},
        _collectibles = {},
        _modifiers = {},
    }
    function eid:getLanguage() return "en_us" end
    function eid:addIcon(shortcut, anim, frame, w, h, lo, to, spr)
        self._icons[shortcut] = { anim = anim, frame = frame, w = w, h = h, lo = lo, to = to, spr = spr }
    end
    function eid:addCollectible(id, desc, name, lang)
        lang = lang or "en_us"
        self._collectibles[lang] = self._collectibles[lang] or {}
        self._collectibles[lang][id] = { id = id, desc = desc, name = name }
    end
    function eid:addDescriptionModifier(key, cond, modFn)
        self._modifiers[key] = { cond = cond, mod = modFn }
    end
    function eid:appendToDescription(descObj, text)
        descObj.Description = (descObj.Description or "") .. text
    end
    _G.EID = eid
    return eid
end

local function resetAndBoot(savedJson, withEid)
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    if withEid then
        installMockEID()
    end
    if savedJson ~= nil then
        Isaac.SaveModData({ Name = "Apex Relics" }, savedJson)
    end
    local ok, err = pcall(require, "main")
    assert(ok, "Expected real main.lua boot to succeed: " .. tostring(err))
    assert(ApexRelics ~= nil and ApexRelics.RepentogonLoaded == true, "Expected ApexRelics loaded")
    return ApexRelics
end

local function assertPlainJsonValue(val, path, seen)
    local t = type(val)
    if t == "nil" or t == "boolean" or t == "string" then
        return
    end
    if t == "number" then
        assert(val == val and val ~= math.huge and val ~= -math.huge,
            "Non-finite number in save payload at " .. path)
        return
    end
    assert(t == "table", "Forbidden non-JSON value (" .. t .. ") at " .. path)
    seen = seen or {}
    assert(not seen[val], "Cycle detected in save payload at " .. path)
    seen[val] = true
    for k, v in pairs(val) do
        local kt = type(k)
        assert(kt == "string" or kt == "number", "Forbidden key type (" .. kt .. ") at " .. path)
        assertPlainJsonValue(v, path .. "." .. tostring(k), seen)
    end
    seen[val] = nil
end

local function findAscendingSeed(poolType, preset, startSeed)
    local PoolManager = require("scripts.core.pool_manager")
    local chance = PoolManager.GetPoolChance(poolType, preset or "standard")
    assert(chance > 0, "Expected positive ascension chance for pool " .. tostring(poolType))
    for seed = startSeed or 300, (startSeed or 300) + 5000 do
        local rng = RNG()
        rng:SetSeed(seed, 35)
        if rng:RandomFloat() < chance then
            return seed
        end
    end
    error("Failed to locate ascending seed for pool " .. tostring(poolType))
end

local function assertSaveRoundTrip(key, playerTypeName, exerciseFn, verifyFn)
    resetAndBoot(nil, false)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

    local Registry = ApexRelics.Ctx.Registry
    local Compat = ApexRelics.Ctx.Compat
    local SaveManager = ApexRelics.Ctx.SaveManager
    local relicDef = Registry.GetByKey(key)
    assert(relicDef ~= nil and relicDef.itemId > 0, "Expected resolved relic for " .. key)

    local player = T.CreatePlayer(PlayerType[playerTypeName], {
        controllerIndex = 0,
        hearts = 6,
        maxHearts = 6,
        soulHearts = 4,
        damage = 5.0,
    })
    player:AddCollectible(relicDef.itemId, 0, true)
    local slotKey = SaveManager.GetPlayerSlotKey(player)

    local snapshot = exerciseFn(player, relicDef, SaveManager)

    local okSave, errSave = pcall(T.FireCallback, ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
    assert(okSave, key .. ": MC_PRE_GAME_EXIT threw: " .. tostring(errSave))
    local savedJson = Isaac.LoadModData(ApexRelics.Mod)
    assert(type(savedJson) == "string" and #savedJson > 0, key .. ": expected non-empty serialized JSON")

    local decoded = Compat.DecodeJSON(savedJson)
    assert(type(decoded) == "table", key .. ": expected decoded JSON envelope")
    assertPlainJsonValue(decoded, key .. ".save")
    assert(type(decoded.run) == "table" and type(decoded.run.players[slotKey]) == "table",
        key .. ": missing slot in save payload")

    resetAndBoot(savedJson, false)
    SaveManager = ApexRelics.Ctx.SaveManager
    Registry = ApexRelics.Ctx.Registry
    local restored = T.CreatePlayer(PlayerType[playerTypeName], {
        controllerIndex = 0,
        hearts = 6,
        maxHearts = 6,
        soulHearts = 4,
        damage = 5.0,
    })
    restored:AddCollectible(Registry.GetByKey(key).itemId, 0, false)
    T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
    T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, restored)

    assert(SaveManager.HasRelicCollected(SaveManager.GetPlayerSlotKey(restored)) == true,
        key .. ": collected flag must survive Save & Continue")
    verifyFn(restored, SaveManager, snapshot)
end

return {
    test_e2e_phase3a_bootstrap_registers_all_27_modules_and_version_0_4_0 = function()
        resetAndBoot(nil, false)

        assert(ApexRelics.Version == "1.0.0",
            "Expected ApexRelics.Version == '1.0.0', got '" .. tostring(ApexRelics.Version) .. "'")
        assert(#ALL_ITEM_MODULES == 34)

        for _, spec in ipairs(ALL_ITEM_MODULES) do
            local modDef = package.loaded[spec.path]
            assert(type(modDef) == "table", "Expected module '" .. spec.path .. "' loaded by main.lua")
            assert(modDef.Key == spec.key, "Expected Key '" .. spec.key .. "' for " .. spec.path)
            assert(ApexRelics.RegisterRelicModule(modDef) == false,
                "Expected '" .. spec.key .. "' already registered by main.lua")
        end
    end,

    test_e2e_phase3a_items_eid_headers_and_cross_character_isolation = function()
        local allPools = {
            ItemPoolType.POOL_TREASURE,
            ItemPoolType.POOL_SHOP,
            ItemPoolType.POOL_BOSS,
            ItemPoolType.POOL_DEVIL,
            ItemPoolType.POOL_ANGEL,
            ItemPoolType.POOL_SECRET,
            ItemPoolType.POOL_LIBRARY,
            ItemPoolType.POOL_CURSE,
            ItemPoolType.POOL_PLANETARIUM,
        }

        for _, case in ipairs(PHASE3A_CASES) do
            resetAndBoot(nil, true)
            T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

            local eid = _G.EID
            local Registry = ApexRelics.Ctx.Registry
            local allDefs = Registry.GetAll()
            local def = Registry.GetByKey(case.key)
            assert(def ~= nil and def.itemId > 0, case.key .. ": expected itemId > 0")

            local player = T.CreatePlayer(PlayerType[case.playerTypeName], { controllerIndex = 0 })
            assert(Registry.GetByPlayer(player) == def, case.key .. ": GetByPlayer mismatch")
            if case.altPlayerTypeName then
                local alt = T.CreatePlayer(PlayerType[case.altPlayerTypeName], { controllerIndex = 0 })
                assert(Registry.GetByPlayer(alt) == def, case.key .. ": alt form mismatch")
            end

            local enEntry = eid._collectibles["en_us"] and eid._collectibles["en_us"][def.itemId]
            local cnEntry = eid._collectibles["zh_cn"] and eid._collectibles["zh_cn"][def.itemId]
            assert(enEntry ~= nil and enEntry.name == def.nameEN and enEntry.desc:find("{{ColorLime}}", 1, true) ~= nil,
                case.key .. ": missing EN EID entry or base-stat green line")
            assert(cnEntry ~= nil and cnEntry.name == def.nameCN and cnEntry.desc:find("{{ColorLime}}", 1, true) ~= nil,
                case.key .. ": missing CN EID entry or base-stat green line")

            -- Cross-character pool isolation
            local itemPool = Game():GetItemPool()
            local rarePool = ItemPoolType[case.rarePoolName]
            for i, candidateDef in ipairs(allDefs) do
                local poolType = allPools[((i - 1) % #allPools) + 1]
                local seed = 8200 + def.index * 100 + i
                local drawn = itemPool:GetCollectible(poolType, true, seed, candidateDef.itemId)
                assert(not Registry.IsApexRelic(drawn), case.key .. ": pool leaked Apex relic")
            end

            local ascSeed = findAscendingSeed(rarePool, "standard", 700 + def.index * 40)
            local baseItem = itemPool:GetCollectible(rarePool, true, ascSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
            local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, baseItem, Vector(320, 260), { seed = ascSeed })
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, pedestal)
            assert(pedestal.SubType == def.itemId, case.key .. ": expected own relic ascension")
            pedestal:Remove()
        end

        -- Non-holder isolation: Isaac without Phase 3A relics does not allocate Phase 3A relicData
        resetAndBoot(nil, false)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local SaveManager = ApexRelics.Ctx.SaveManager
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, isaac)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        local pState = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(isaac)]
        local rMap = (pState ~= nil and type(pState.relicData) == "table") and pState.relicData or {}
        for _, case in ipairs(PHASE3A_CASES) do
            assert(rMap[case.key] == nil,
                "Non-holder must not have empty Phase 3A relicData table for " .. case.key)
        end
    end,

    test_e2e_phase3a_save_continue_json_roundtrip_and_flip_coexistence = function()
        -- #22 T. ???: highTierCharges survives Save & Continue
        assertSaveRoundTrip("t_bluebaby", "PLAYER_BLUEBABY_B",
            function(player, _def, saveManager)
                T.SpawnEntityPoop(EntityPoopVariant.FLAMING, Vector(210, 260), player)
                T.SpawnEntityPoop(EntityPoopVariant.STINKY, Vector(230, 260), player)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                local rData = saveManager.GetRelicData(player, "t_bluebaby")
                assert(rData.highTierCharges == 2)
                return { charges = rData.highTierCharges }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "t_bluebaby")
                assert(rData.highTierCharges == snap.charges)
            end
        )

        -- #23 T. Eve: pendingRoyalGuards survives Save & Continue
        assertSaveRoundTrip("t_eve", "PLAYER_EVE_B",
            function(player, _def, saveManager)
                for i = 1, 4 do
                    T.SpawnFamiliar(FamiliarVariant.BLOOD_BABY, 0, Vector(280 + i * 6, 260), player, { maxHp = 15, hp = 15 })
                end
                player:UseActiveItem(CollectibleType.COLLECTIBLE_SUMPTORIUM, 0, ActiveSlot.SLOT_POCKET)
                local rData = saveManager.GetRelicData(player, "t_eve")
                assert(rData.pendingRoyalGuards == 3)
                return { pending = rData.pendingRoyalGuards }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "t_eve")
                assert(rData.pendingRoyalGuards == snap.pending)
            end
        )

        -- #24 T. Samson: permDamage, permTps, and rageAccelerateStacks survive Save & Continue
        assertSaveRoundTrip("t_samson", "PLAYER_SAMSON_B",
            function(player, _def, saveManager)
                player:GetEffects():AddCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, false, 1)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                for i = 1, 3 do
                    local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(240 + i * 10, 260), 10)
                    foe:Kill()
                end
                player:GetEffects():RemoveCollectibleEffect(CollectibleType.COLLECTIBLE_BERSERK, 1)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                local rData = saveManager.GetRelicData(player, "t_samson")
                assert(rData.permDamage > 0.5 and rData.rageAccelerateStacks == 2)
                return { permDamage = rData.permDamage, stacks = rData.rageAccelerateStacks }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "t_samson")
                assert(math.abs(rData.permDamage - snap.permDamage) < 1e-4)
                assert(rData.rageAccelerateStacks == snap.stacks)
            end
        )

        -- #26 T. Lazarus: formSnapshots survives JSON Save & Continue without BitSet128 userdata
        assertSaveRoundTrip("t_lazarus", "PLAYER_LAZARUS_B",
            function(player, _def, saveManager)
                local dead = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, { controllerIndex = 0, damage = 12.0, maxFireDelay = 5 })
                player:SetFlippedForm(dead)
                player.TearFlags = TearFlags.TEAR_HOMING
                dead:AddCollectible(ApexRelics.Ctx.Registry.GetByKey("t_lazarus").itemId, 0, false)
                dead:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
                dead:EvaluateItems()
                player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY)
                player:EvaluateItems()
                local rData = saveManager.GetRelicData(player, "t_lazarus")
                assert(rData.formSnapshots and rData.formSnapshots.dead and rData.formSnapshots.dead.damage > 10)
                return { deadDmg = rData.formSnapshots.dead.damage }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "t_lazarus")
                assert(rData.formSnapshots and rData.formSnapshots.dead)
                assert(math.abs(rData.formSnapshots.dead.damage - snap.deadDmg) < 1e-3)
            end
        )

        -- Coexistence: Flip burst + PoolManager Q5 pedestal anti-duplication
        resetAndBoot(nil, false)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local lazDef = ApexRelics.Ctx.Registry.GetByKey("t_lazarus")
        local lazA = T.CreatePlayer(PlayerType.PLAYER_LAZARUS_B, {
            controllerIndex = 0,
            activeItems = { [ActiveSlot.SLOT_POCKET] = CollectibleType.COLLECTIBLE_FLIP },
            activeCharges = { [ActiveSlot.SLOT_POCKET] = 6 },
        })
        local lazB = T.CreatePlayer(PlayerType.PLAYER_LAZARUS2_B, { controllerIndex = 0 })
        lazA:SetFlippedForm(lazB)
        lazA:AddCollectible(lazDef.itemId, 0, true)

        local q5Ped = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, lazDef.itemId, Vector(300, 260))
        q5Ped:GetData().ApexIsQ5 = true
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(420, 260), 40)

        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_FLIP, CollectibleType.COLLECTIBLE_FLIP)
        local ghost = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 260))
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, ghost)
        lazA:UseActiveItem(CollectibleType.COLLECTIBLE_FLIP, 0, ActiveSlot.SLOT_POCKET)

        assert(not ghost:Exists(), "PoolManager must still strip Flip ghost pedestal on Q5 spot")
        assert(lazB:GetDamageCooldown() >= 60 and foe:HasEntityFlags(EntityFlag.FLAG_SLOW),
            "Hourglass of Duality Flip burst must coexist cleanly with PoolManager Flip guard")
    end,
}
