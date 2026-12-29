-- End-to-end Phase 2B integration suite booting real main.lua with all 20 active
-- relic modules (all 17 Normal + 3 Phase 1 Tainted) under 1.0.12e and Repentance+.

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

local PHASE2B_CASES = {
    {
        key = "eden",
        playerTypeName = "PLAYER_EDEN",
        rarePoolName = "POOL_SECRET",
    },
    {
        key = "lilith",
        playerTypeName = "PLAYER_LILITH",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "keeper",
        playerTypeName = "PLAYER_KEEPER",
        rarePoolName = "POOL_SHOP",
    },
    {
        key = "apollyon",
        playerTypeName = "PLAYER_APOLLYON",
        rarePoolName = "POOL_PLANETARIUM",
    },
    {
        key = "forgotten",
        playerTypeName = "PLAYER_THEFORGOTTEN",
        altPlayerTypeName = "PLAYER_THESOUL",
        rarePoolName = "POOL_CURSE",
    },
    {
        key = "bethany",
        playerTypeName = "PLAYER_BETHANY",
        rarePoolName = "POOL_ANGEL",
    },
    {
        key = "jacob_esau",
        playerTypeName = "PLAYER_JACOB",
        altPlayerTypeName = "PLAYER_ESAU",
        rarePoolName = "POOL_ANGEL",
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
    for seed = startSeed or 200, (startSeed or 200) + 5000 do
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
    T.RegisterCollectibleConfig(101, { Name = "Q3 Test A", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(102, { Name = "Q4 Test B", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_SAD_ONION, { Name = "Sad Onion", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(CollectibleType.COLLECTIBLE_R_KEY, { Name = "R Key", Type = ItemType.ITEM_ACTIVE, Quality = 4 })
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
        coins = 30,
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
    T.RegisterCollectibleConfig(101, { Name = "Q3 Test A", Type = ItemType.ITEM_PASSIVE, Quality = 3 })
    T.RegisterCollectibleConfig(102, { Name = "Q4 Test B", Type = ItemType.ITEM_PASSIVE, Quality = 4 })
    SaveManager = ApexRelics.Ctx.SaveManager
    Registry = ApexRelics.Ctx.Registry
    local restored = T.CreatePlayer(PlayerType[playerTypeName], {
        controllerIndex = 0,
        hearts = 6,
        maxHearts = 6,
        coins = 30,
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
    test_e2e_phase2b_bootstrap_registers_all_20_modules_and_version_0_3_0 = function()
        resetAndBoot(nil, false)

        assert(ApexRelics.Version == "1.0.0",
            "Expected ApexRelics.Version == '1.0.0', got '" .. tostring(ApexRelics.Version) .. "'")
        assert(ApexRelics.Ctx ~= nil and ApexRelics.Ctx.BaseStats ~= nil and ApexRelics.Ctx.Utils ~= nil,
            "Expected Ctx.BaseStats and Ctx.Utils exposed")

        for _, spec in ipairs(ALL_ITEM_MODULES) do
            local modDef = package.loaded[spec.path]
            assert(type(modDef) == "table", "Expected module '" .. spec.path .. "' loaded by main.lua")
            assert(modDef.Key == spec.key, "Expected Key '" .. spec.key .. "' for " .. spec.path)
            assert(ApexRelics.RegisterRelicModule(modDef) == false,
                "Expected '" .. spec.key .. "' already registered by main.lua")
        end
    end,

    test_e2e_phase2b_items_eid_headers_and_cross_character_isolation = function()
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

        for _, case in ipairs(PHASE2B_CASES) do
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
                local seed = 7200 + def.index * 100 + i
                local drawn = itemPool:GetCollectible(poolType, true, seed, candidateDef.itemId)
                assert(not Registry.IsApexRelic(drawn), case.key .. ": pool leaked Apex relic")
            end

            local ascSeed = findAscendingSeed(rarePool, "standard", 500 + def.index * 40)
            local baseItem = itemPool:GetCollectible(rarePool, true, ascSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
            local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, baseItem, Vector(320, 260), { seed = ascSeed })
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, pedestal)
            assert(pedestal.SubType == def.itemId, case.key .. ": expected own relic ascension")
            pedestal:Remove()
        end

        -- Non-holder isolation: Isaac without Phase 2B relics does not create Phase 2B relicData or trigger hooks
        resetAndBoot(nil, false)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local SaveManager = ApexRelics.Ctx.SaveManager
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, isaac)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        assert(isaac:GetMaxCoins() == 99, "Non-holder Isaac must not get Keeper 999 coin cap")
        local pState = SaveManager.GetRunState().players[SaveManager.GetPlayerSlotKey(isaac)]
        local rMap = (pState ~= nil and type(pState.relicData) == "table") and pState.relicData or {}
        for _, case in ipairs(PHASE2B_CASES) do
            assert(rMap[case.key] == nil,
                "Non-holder must not have empty Phase 2B relicData table for " .. case.key)
        end
    end,

    test_e2e_phase2b_save_continue_json_roundtrip = function()
        -- #10 Eden: compiled pair + Boss 3-choice pedestals survive Save & Continue (and PoolManager never hijacks Keep A)
        assertSaveRoundTrip("eden", "PLAYER_EDEN",
            function(player, def, saveManager)
                Game():GetLevel():SetStage(LevelStage.STAGE1_1, StageType.STAGETYPE_ORIGINAL)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                -- Prime a same-frame secret-pool draw so PoolManager has a live cached pool right before Boss clean award
                Game():GetItemPool():GetCollectible(ItemPoolType.POOL_SECRET, true, 1234, CollectibleType.COLLECTIBLE_SAD_ONION)
                local room = Game():GetRoom()
                room:SetType(RoomType.ROOM_BOSS)
                T.FireCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD)
                local rData = saveManager.GetRelicData(player, "eden")
                local choiceCount = 0
                local keepASeen = false
                for _, entry in pairs(saveManager.GetRunState().edenChoices) do
                    choiceCount = choiceCount + 1
                    if entry.choice == "keep_a" and entry.itemId == rData.compiledA and entry.itemId ~= def.itemId then
                        keepASeen = true
                    end
                end
                assert(choiceCount == 3 and keepASeen, "Expected 3 persisted edenChoices with un-hijacked Keep A")
                return { compA = rData.compiledA, compB = rData.compiledB, choiceCount = choiceCount }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "eden")
                assert(rData.compiledA == snap.compA and rData.compiledB == snap.compB)
                local Compat = ApexRelics.Ctx.Compat
                assert(Compat.GetInnateCollectibleCount(player, snap.compA, "apex_eden") == 1)
                assert(Compat.GetInnateCollectibleCount(player, snap.compB, "apex_eden") == 1)
                local restoredChoices = 0
                for _ in pairs(saveManager.GetRunState().edenChoices) do
                    restoredChoices = restoredChoices + 1
                end
                assert(restoredChoices == 3, "Expected 3 edenChoices preserved across Save & Continue")
            end
        )

        -- #12 Lilith: activeEchoStacks survives Save & Continue
        assertSaveRoundTrip("lilith", "PLAYER_LILITH",
            function(player, _def, saveManager)
                player:UseActiveItem(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS, 0, ActiveSlot.SLOT_PRIMARY)
                T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
                local rData = saveManager.GetRelicData(player, "lilith")
                assert(rData.activeEchoStacks == 1)
                return { active = rData.activeEchoStacks }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "lilith")
                assert(rData.activeEchoStacks == snap.active)
                assert(player:GetEffects():GetCollectibleEffectNum(CollectibleType.COLLECTIBLE_BOX_OF_FRIENDS) == snap.active)
            end
        )

        -- #13 Keeper: goldMag + re-applied innate Deep Pockets survive Save & Continue
        assertSaveRoundTrip("keeper", "PLAYER_KEEPER",
            function(player, _def, saveManager)
                local dime = T.SpawnPickup(PickupVariant.PICKUP_COIN, CoinSubType.COIN_DIME, Vector(300, 280), { seed = 9501 })
                T.TriggerPickupCollision(dime, player, false)
                local rData = saveManager.GetRelicData(player, "keeper")
                assert(rData.goldMag == 15)
                return { goldMag = rData.goldMag }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "keeper")
                local Compat = ApexRelics.Ctx.Compat
                assert(rData.goldMag == snap.goldMag)
                assert(Compat.GetInnateCollectibleCount(player, CollectibleType.COLLECTIBLE_DEEP_POCKETS, "apex_keeper") == 1)
                assert(player:GetMaxCoins() == 999)
            end
        )

        -- #14 Apollyon: voidCount, refinedStats, and absorbedActives survive Save & Continue
        assertSaveRoundTrip("apollyon", "PLAYER_APOLLYON",
            function(player, _def, saveManager)
                local p1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_SAD_ONION, Vector(300, 280), { seed = 9601 })
                local p2 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_R_KEY, Vector(320, 280), { seed = 9602 })
                T.TriggerPickupVoided(p1, false)
                T.TriggerPickupVoided(p2, false)
                local rData = saveManager.GetRelicData(player, "apollyon")
                assert(rData.voidCount == 2 and #rData.absorbedActives == 1 and rData.refinedStats.damage > 0)
                return { voidCount = rData.voidCount, dmg = rData.refinedStats.damage }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "apollyon")
                assert(rData.voidCount == snap.voidCount)
                assert(#rData.absorbedActives == 1)
                assert(math.abs(rData.refinedStats.damage - snap.dmg) < 1e-4)
            end
        )

        -- #16 Bethany: seraphimCount survives Save & Continue
        assertSaveRoundTrip("bethany", "PLAYER_BETHANY",
            function(player, _def, saveManager)
                for i = 1, 8 do
                    player:AddWisp(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES, Vector(320 + i * 4, 280), true)
                end
                T.AdvanceFrames(15)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                local rData = saveManager.GetRelicData(player, "bethany")
                assert(rData.seraphimCount == 1)
                return { seraphimCount = rData.seraphimCount }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "bethany")
                assert(rData.seraphimCount == snap.seraphimCount)
            end
        )
    end,
}
