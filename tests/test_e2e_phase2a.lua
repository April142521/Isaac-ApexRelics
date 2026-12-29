-- End-to-end Phase 2A integration suite booting real main.lua with all 13 active
-- relic modules under both REPENTOGON 1.0.12e and Repentance+.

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

local PHASE2A_CASES = {
    {
        key = "cain",
        playerTypeName = "PLAYER_CAIN",
        rarePoolName = "POOL_SHOP",
    },
    {
        key = "judas",
        playerTypeName = "PLAYER_JUDAS",
        altPlayerTypeName = "PLAYER_BLACKJUDAS",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "bluebaby",
        playerTypeName = "PLAYER_BLUEBABY",
        rarePoolName = "POOL_ANGEL",
    },
    {
        key = "eve",
        playerTypeName = "PLAYER_EVE",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "samson",
        playerTypeName = "PLAYER_SAMSON",
        rarePoolName = "POOL_TREASURE",
    },
    {
        key = "azazel",
        playerTypeName = "PLAYER_AZAZEL",
        rarePoolName = "POOL_DEVIL",
    },
    {
        key = "lazarus",
        playerTypeName = "PLAYER_LAZARUS",
        altPlayerTypeName = "PLAYER_LAZARUS2",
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
    function eid:getLanguage()
        return "en_us"
    end
    function eid:addIcon(shortcut, animName, animFrame, width, height, leftOffset, topOffset, spriteObj)
        self._icons[shortcut] = {
            animName = animName,
            animFrame = animFrame,
            width = width,
            height = height,
            leftOffset = leftOffset,
            topOffset = topOffset,
            sprite = spriteObj,
        }
    end
    function eid:addCollectible(id, desc, name, language)
        local lang = language or "en_us"
        self._collectibles[lang] = self._collectibles[lang] or {}
        self._collectibles[lang][id] = { id = id, desc = desc, name = name }
    end
    function eid:addDescriptionModifier(key, condFn, modFn)
        self._modifiers[key] = { cond = condFn, mod = modFn }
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
    assert(ApexRelics ~= nil and ApexRelics.RepentogonLoaded == true, "Expected ApexRelics loaded with REPENTOGON")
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
    assert(t == "table", "Forbidden non-JSON value (" .. t .. ") in save payload at " .. path)
    seen = seen or {}
    assert(not seen[val], "Cycle detected in save payload at " .. path)
    seen[val] = true
    for k, v in pairs(val) do
        local kt = type(k)
        assert(kt == "string" or kt == "number",
            "Forbidden key type (" .. kt .. ") in save payload at " .. path)
        assertPlainJsonValue(v, path .. "." .. tostring(k), seen)
    end
    seen[val] = nil
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function firePlayerDamage(player, amount, flags)
    return T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, player.Type, player, amount or 1, flags or 0, nil, 0)
end

local function findAscendingSeed(poolType, preset, startSeed)
    local PoolManager = require("scripts.core.pool_manager")
    local chance = PoolManager.GetPoolChance(poolType, preset or "standard")
    assert(chance > 0, "Expected positive ascension chance for pool " .. tostring(poolType))
    for seed = startSeed or 100, (startSeed or 100) + 5000 do
        local rng = RNG()
        rng:SetSeed(seed, 35)
        if rng:RandomFloat() < chance then
            return seed
        end
    end
    error("Failed to locate ascending pedestal seed for pool " .. tostring(poolType))
end

local function assertSaveRoundTrip(key, playerTypeName, exerciseFn, verifyFn)
    -- 1) Boot fresh run and populate Phase 2A relicData via real callbacks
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
        coins = 30,
        damage = 5.0,
        luck = 2.0,
    })
    player:AddCollectible(relicDef.itemId, 0, true)
    local slotKey = SaveManager.GetPlayerSlotKey(player)

    local snapshot = exerciseFn(player, relicDef, SaveManager)

    -- 2) Save via MC_PRE_GAME_EXIT and validate JSON has zero userdata/non-finite values
    local okSave, errSave = pcall(T.FireCallback, ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
    assert(okSave, key .. ": MC_PRE_GAME_EXIT threw: " .. tostring(errSave))
    local savedJson = Isaac.LoadModData(ApexRelics.Mod)
    assert(type(savedJson) == "string" and #savedJson > 0, key .. ": expected non-empty serialized JSON")

    local decoded = Compat.DecodeJSON(savedJson)
    assert(type(decoded) == "table", key .. ": expected decoded JSON envelope table")
    assertPlainJsonValue(decoded, key .. ".save")
    assert(type(decoded.run) == "table" and type(decoded.run.players) == "table",
        key .. ": missing run.players in decoded save payload")
    assert(type(decoded.run.players[slotKey]) == "table",
        key .. ": missing player slot '" .. tostring(slotKey) .. "' in decoded save payload")

    -- 3) Reload in real Isaac continue order (MC_POST_NEW_ROOM -> MC_POST_GAME_STARTED(true))
    resetAndBoot(savedJson, false)
    SaveManager = ApexRelics.Ctx.SaveManager
    Registry = ApexRelics.Ctx.Registry
    local restoredPlayer = T.CreatePlayer(PlayerType[playerTypeName], {
        controllerIndex = 0,
        hearts = 6,
        maxHearts = 6,
        coins = 30,
        damage = 5.0,
        luck = 2.0,
    })
    restoredPlayer:AddCollectible(Registry.GetByKey(key).itemId, 0, true)
    T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

    assert(SaveManager.HasRelicCollected(SaveManager.GetPlayerSlotKey(restoredPlayer)) == true,
        key .. ": expected collected flag preserved across Save & Continue")
    verifyFn(restoredPlayer, SaveManager, snapshot)
end

return {
    test_e2e_phase2a_bootstrap_registers_all_13_modules = function()
        resetAndBoot(nil, false)

        assert(ApexRelics.Version == "1.0.0",
            "Expected ApexRelics.Version == '1.0.0', got '" .. tostring(ApexRelics.Version) .. "'")
        assert(ApexRelics.RepentogonLoaded == true, "Expected REPENTOGON loaded")
        assert(type(ApexRelics.Ctx) == "table" and ApexRelics.Ctx.Utils ~= nil,
            "Expected ApexRelics.Ctx.Utils wired by main.lua")

        for _, spec in ipairs(ALL_ITEM_MODULES) do
            local modDef = package.loaded[spec.path]
            assert(type(modDef) == "table",
                "Expected module '" .. spec.path .. "' to be loaded by main.lua")
            assert(modDef.Key == spec.key,
                "Expected module '" .. spec.path .. "' Key == '" .. spec.key .. "', got '" .. tostring(modDef.Key) .. "'")
            assert(ApexRelics.RegisterRelicModule(modDef) == false,
                "Expected module '" .. spec.key .. "' to already be registered by main.lua (duplicate RegisterRelicModule must return false)")
        end

        local allDefs = ApexRelics.Ctx.Registry.GetAll()
        assert(#allDefs == 34, "Expected 34 registry entries, got " .. tostring(#allDefs))
        for _, def in ipairs(allDefs) do
            assert(def.itemId > 0, "Expected resolved itemId > 0 for " .. def.key)
        end
    end,

    test_e2e_phase2a_items_eid_and_cross_character_isolation = function()
        local allPools = {
            ItemPoolType.POOL_TREASURE,
            ItemPoolType.POOL_SHOP,
            ItemPoolType.POOL_BOSS,
            ItemPoolType.POOL_DEVIL,
            ItemPoolType.POOL_ANGEL,
            ItemPoolType.POOL_SECRET,
            ItemPoolType.POOL_LIBRARY,
            ItemPoolType.POOL_CURSE,
        }

        for _, case in ipairs(PHASE2A_CASES) do
            resetAndBoot(nil, true)
            T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

            local eid = _G.EID
            local Registry = ApexRelics.Ctx.Registry
            local allDefs = Registry.GetAll()
            local def = Registry.GetByKey(case.key)
            assert(def ~= nil and def.itemId > 0, case.key .. ": expected itemId > 0")

            local player = T.CreatePlayer(PlayerType[case.playerTypeName], { controllerIndex = 0 })
            local resolvedByPlayer = Registry.GetByPlayer(player)
            assert(resolvedByPlayer ~= nil and resolvedByPlayer.key == case.key,
                case.key .. ": Registry.GetByPlayer mismatch")

            if case.altPlayerTypeName then
                local altPlayer = T.CreatePlayer(PlayerType[case.altPlayerTypeName], { controllerIndex = 0 })
                local resolvedAlt = Registry.GetByPlayer(altPlayer)
                assert(resolvedAlt ~= nil and resolvedAlt.key == case.key,
                    case.key .. ": sub-form " .. case.altPlayerTypeName .. " must map to " .. case.key)
            end

            local enEntry = eid._collectibles["en_us"] and eid._collectibles["en_us"][def.itemId]
            local cnEntry = eid._collectibles["zh_cn"] and eid._collectibles["zh_cn"][def.itemId]
            assert(enEntry ~= nil and enEntry.name == def.nameEN and enEntry.desc:find("{{ApexQ5}}", 1, true) ~= nil,
                case.key .. ": missing or invalid EN EID entry")
            assert(cnEntry ~= nil and cnEntry.name == def.nameCN and cnEntry.desc:find("{{ApexQ5}}", 1, true) ~= nil,
                case.key .. ": missing or invalid CN EID entry")

            -- Cross-character pool guard: foreign Apex IDs never leak through GetCollectible or pedestal ascension.
            local itemPool = Game():GetItemPool()
            local rarePool = ItemPoolType[case.rarePoolName]
            for i, candidateDef in ipairs(allDefs) do
                local poolType = allPools[((i - 1) % #allPools) + 1]
                local seed = 6100 + def.index * 100 + i
                local drawn = itemPool:GetCollectible(poolType, true, seed, candidateDef.itemId)
                assert(not Registry.IsApexRelic(drawn),
                    case.key .. ": pool leaked Apex relic id=" .. tostring(drawn))
            end

            local ascSeed = findAscendingSeed(rarePool, "standard", 300 + def.index * 40)
            local baseItem = itemPool:GetCollectible(rarePool, true, ascSeed, CollectibleType.COLLECTIBLE_SAD_ONION)
            local pedestal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, baseItem, Vector(320, 260), { seed = ascSeed })
            T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, PickupVariant.PICKUP_COLLECTIBLE, pedestal)
            assert(pedestal.SubType == def.itemId,
                case.key .. ": expected rare-pool pedestal to ascend only to own relic " .. def.nameEN .. ", got " .. tostring(pedestal.SubType))
            pedestal:Remove()
        end

        -- Non-holder isolation: Isaac without any Phase 2A relics must not trigger Phase 2A hooks.
        resetAndBoot(nil, false)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local SaveManager = ApexRelics.Ctx.SaveManager
        local isaac = T.CreatePlayer(PlayerType.PLAYER_ISAAC, {
            controllerIndex = 0,
            hearts = 1,
            maxHearts = 4,
            coins = 30,
            damage = 4.0,
        })
        local room = Game():GetRoom()
        room:SetType(RoomType.ROOM_DEVIL)
        local deal = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = PickupPrice.PRICE_ONE_HEART, seed = 90101 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_INIT, deal.Variant, deal)
        assert(deal.Price == PickupPrice.PRICE_ONE_HEART, "Judas dual-track price rewrite must not affect non-holder Isaac")
        T.TriggerShopPurchase(deal, isaac, PickupPrice.PRICE_ONE_HEART)

        local chest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 90102 })
        T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, chest.Variant, chest)

        local poop = T.AddPoop(Vector(220, 220))
        poop:Destroy(true)
        T.TriggerPoopUpdate(poop)
        T.FireCallback(ModCallbacks.MC_POST_UPDATE)

        firePlayerDamage(isaac, 1, DamageFlag.DAMAGE_IV_BAG)
        local lethalRes = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, isaac, 2, 0, nil, 0)
        assert(lethalRes == nil, "Lazarus shroud shield must not intercept damage for non-holder Isaac")

        assert((SaveManager.GetRelicData(isaac, "cain").openedChests or nil) == nil, "cain relicData must stay untouched for Isaac")
        assert((SaveManager.GetRelicData(isaac, "judas").betrayalDeals or 0) == 0, "judas betrayalDeals must stay 0 for Isaac")
        assert((SaveManager.GetRelicData(isaac, "bluebaby").poopsDestroyed or 0) == 0, "bluebaby poopsDestroyed must stay 0 for Isaac")
        assert((SaveManager.GetRelicData(isaac, "eve").floorRavens or 0) == 0, "eve floorRavens must stay 0 for Isaac")
        assert((SaveManager.GetRelicData(isaac, "samson").rageStacks or 0) == 0, "samson rageStacks must stay 0 for Isaac")
        assert(SaveManager.GetRelicData(isaac, "lazarus").shroudShieldReady == nil, "lazarus shroudShieldReady must stay untouched for Isaac")
    end,

    test_e2e_phase2a_save_continue_json_roundtrip = function()
        -- #3 Cain: openedChests seed latch
        assertSaveRoundTrip("cain", "PLAYER_CAIN",
            function(player, _def, saveManager)
                local chest = T.SpawnPickup(PickupVariant.PICKUP_CHEST, 0, Vector(300, 260), { seed = 424242 })
                T.FireCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, chest.Variant, chest)
                local rData = saveManager.GetRelicData(player, "cain")
                assert(type(rData.openedChests) == "table" and rData.openedChests["424242"] == true,
                    "Expected cain openedChests['424242'] == true")
                return { seedKey = "424242" }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "cain")
                assert(type(rData.openedChests) == "table" and rData.openedChests[snap.seedKey] == true,
                    "cain openedChests latch did not survive Save & Continue")
            end
        )

        -- #4 Judas: traitor kill + Devil betrayal deal shared with Black Judas
        assertSaveRoundTrip("judas", "PLAYER_JUDAS",
            function(player, _def, saveManager)
                local room = Game():GetRoom()
                room:SetClear(false)
                local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(320, 220), 20)
                T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
                foe:Kill()

                room:SetType(RoomType.ROOM_DEVIL)
                local d1 = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, CollectibleType.COLLECTIBLE_BRIMSTONE, Vector(260, 240), { price = 15, seed = 44001 })
                T.TriggerShopPurchase(d1, player, 15)

                local rData = saveManager.GetRelicData(player, "judas")
                assert(rData.betrayalDeals == 1, "Expected judas betrayalDeals == 1")
                assert(approxEqual(rData.permRegicideDmg, 0.12), "Expected judas permRegicideDmg == 0.12")
                return { deals = rData.betrayalDeals, dmg = rData.permRegicideDmg }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "judas")
                assert(rData.betrayalDeals == snap.deals, "judas betrayalDeals did not restore")
                assert(approxEqual(rData.permRegicideDmg, snap.dmg), "judas permRegicideDmg did not restore")
                player:ChangePlayerType(PlayerType.PLAYER_BLACKJUDAS)
                local bjData = saveManager.GetRelicData(player, "judas")
                assert(bjData.betrayalDeals == snap.deals, "BLACKJUDAS must share restored betrayalDeals")
            end
        )

        -- #5 Blue Baby: poopsDestroyed persisted
        assertSaveRoundTrip("bluebaby", "PLAYER_BLUEBABY",
            function(player, _def, saveManager)
                T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
                local poop = T.AddPoop(Vector(280, 240))
                poop:Destroy(true)
                T.TriggerPoopUpdate(poop)
                T.FireCallback(ModCallbacks.MC_POST_UPDATE)
                local rData = saveManager.GetRelicData(player, "bluebaby")
                assert(rData.poopsDestroyed == 1, "Expected bluebaby poopsDestroyed == 1")
                return { poopsDestroyed = rData.poopsDestroyed }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "bluebaby")
                assert(rData.poopsDestroyed == snap.poopsDestroyed, "bluebaby poopsDestroyed did not restore")
            end
        )

        -- #6 Eve: floorRavens + killCounter persisted
        assertSaveRoundTrip("eve", "PLAYER_EVE",
            function(player, _def, saveManager)
                firePlayerDamage(player, 2, DamageFlag.DAMAGE_IV_BAG)
                T.AdvanceFrames(1)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 240), 10)
                foe:Kill()
                local rData = saveManager.GetRelicData(player, "eve")
                assert(rData.floorRavens == 2, "Expected eve floorRavens == 2, got " .. tostring(rData.floorRavens))
                assert(rData.killCounter == 1, "Expected eve killCounter == 1, got " .. tostring(rData.killCounter))
                return { floorRavens = rData.floorRavens, killCounter = rData.killCounter }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "eve")
                assert(rData.floorRavens == snap.floorRavens, "eve floorRavens did not restore")
                assert(rData.killCounter == snap.killCounter, "eve killCounter did not restore")
            end
        )

        -- #7 Samson: permRageDmg + rageStacks persisted
        assertSaveRoundTrip("samson", "PLAYER_SAMSON",
            function(player, _def, saveManager)
                firePlayerDamage(player, 1, 0)
                T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
                firePlayerDamage(player, 1, 0)
                local rData = saveManager.GetRelicData(player, "samson")
                assert(approxEqual(rData.permRageDmg, 0.35), "Expected samson permRageDmg == 0.35")
                assert(rData.rageStacks == 1, "Expected samson rageStacks == 1")
                return { permRageDmg = rData.permRageDmg, rageStacks = rData.rageStacks }
            end,
            function(player, saveManager, snap)
                local rData = saveManager.GetRelicData(player, "samson")
                assert(approxEqual(rData.permRageDmg, snap.permRageDmg), "samson permRageDmg did not restore")
                assert(rData.rageStacks == snap.rageStacks, "samson rageStacks did not restore")
            end
        )

        -- #8 Azazel: active Brimstone mark + release detonation serializes cleanly with zero userdata errors
        assertSaveRoundTrip("azazel", "PLAYER_AZAZEL",
            function(player, _def, _saveManager)
                local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(340, 220), 200)
                local laser = T.SpawnLaser(LaserVariant.THICK_RED, player.Position, 0, player, { timeout = 10 })
                T.TriggerLaserCollision(laser, foe)
                laser:Remove()
                T.AdvanceFrames(1)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                return {}
            end,
            function(player, _saveManager, _snap)
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
            end
        )

        -- #9 Lazarus: shroudShieldReady=false + rebirthBonuses preserved on PLAYER_LAZARUS2
        assertSaveRoundTrip("lazarus", "PLAYER_LAZARUS",
            function(player, _def, saveManager)
                player._hearts = 1
                T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, player)
                local blocked = T.FireCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, nil, player, 2, 0, nil, 0)
                assert(blocked == false, "Expected Shroud Shield to absorb lethal hit")
                player:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
                local rData = saveManager.GetRelicData(player, "lazarus")
                assert(rData.shroudShieldReady == false, "Expected shroudShieldReady == false")
                assert(type(rData.rebirthBonuses) == "table" and rData.rebirthBonuses.damage == 1,
                    "Expected rebirthBonuses.damage == 1")
                return { dmgBonus = rData.rebirthBonuses.damage }
            end,
            function(player, saveManager, snap)
                player:ChangePlayerType(PlayerType.PLAYER_LAZARUS2)
                local rData = saveManager.GetRelicData(player, "lazarus")
                assert(rData.shroudShieldReady == false, "lazarus shroudShieldReady did not restore")
                assert(type(rData.rebirthBonuses) == "table" and rData.rebirthBonuses.damage == snap.dmgBonus,
                    "lazarus rebirthBonuses.damage did not restore")
            end
        )
    end,

    test_e2e_phase2a_in_place_damage_scaling_preserves_extra_source_and_single_dispatch = function()
        -- Verify Judas (crit), Blue Baby (blue-fly bonus), and Samson (Armor-Break)
        -- all scale damage in-place via REPENTOGON { Damage = ... } without
        -- re-dispatching MC_ENTITY_TAKE_DMG or dropping extraSource.
        resetAndBoot(nil, false)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local Registry = ApexRelics.Ctx.Registry
        local SaveManager = ApexRelics.Ctx.SaveManager
        local mod = ApexRelics.Mod
        local room = Game():GetRoom()

        local holder = T.CreatePlayer(PlayerType.PLAYER_JUDAS, {
            controllerIndex = 0,
            hearts = 6,
            maxHearts = 6,
            soulHearts = 8, -- 4 full soul hearts -> Blue Baby fly mult = 1.48x
            damage = 10.0,
        })
        local judasDef = Registry.GetByKey("judas")
        local blueDef = Registry.GetByKey("bluebaby")
        local samsonDef = Registry.GetByKey("samson")
        holder:AddCollectible(judasDef.itemId, 0, true)
        holder:AddCollectible(blueDef.itemId, 0, true)
        holder:AddCollectible(samsonDef.itemId, 0, true)
        -- Pin soulHearts after Option A BaseStats grants (+1 black heart, +2 soul hearts) so Blue Baby tests exact 4-soul-heart 1.48x scaling.
        holder._soulHearts = 8

        -- Guarantee Judas crit (3 deals -> 1.95x) and suppress Blue Baby frost split burst
        SaveManager.GetRelicData(holder, "judas").betrayalDeals = 3
        holder._itemRngs[judasDef.itemId] = {
            RandomFloat = function() return 0.0 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
            GetSeed = function() return 111 end,
            SetSeed = function() end,
        }
        holder._itemRngs[blueDef.itemId] = {
            RandomFloat = function() return 0.99 end,
            RandomInt = function() return 0 end,
            Next = function() return 1 end,
            GetSeed = function() return 222 end,
            SetSeed = function() end,
        }

        -- Stamp foe with Samson Armor-Break (1.5x) via entering uncleared room at full rage
        SaveManager.GetRelicData(holder, "samson").rageStacks = 6
        room:SetClear(false)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(400, 260), 500)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        local fly = holder:AddBlueFlies(1, foe.Position, foe)
        local sentinelExtra = { Tag = "sentinel_extra_source" }
        local seenAmount = nil
        local seenExtra = nil
        local postCalls = 0
        local shouldCancel = false
        mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent, amt, _flags, _src, _cd, extra)
            if ent == foe then
                postCalls = postCalls + 1
                seenAmount = amt
                seenExtra = extra
                if shouldCancel then
                    return false
                end
            end
            return nil
        end)

        -- Direct FireCallback checks chained { Damage = ... } and extraSource survival
        local expected = 10.0 * 1.95 * 1.48 * 1.5
        local res = T.FireCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, foe.Type, foe, 10.0, 0, { Entity = fly }, 0, sentinelExtra)
        assert(type(res) == "table" and approxEqual(res.Damage, expected),
            "Expected combined in-place Damage " .. tostring(expected) .. ", got " .. tostring(res and res.Damage))
        assert(postCalls == 1, "Chained scaling must invoke later hook exactly once, got " .. tostring(postCalls))
        assert(approxEqual(seenAmount, expected), "Later callback must receive scaled Damage, got " .. tostring(seenAmount))
        if T.GetProfile() == "repentance_plus" then
            assert(seenExtra == sentinelExtra, "extraSource must survive intact across all 3 scaling hooks on Rep+")
        else
            -- Real REPENTOGON 1.0.12e main_ex.lua:1339 passes strictly 5 args and drops extraSource.
            assert(seenExtra == nil, "1.0.12e profile mirrors main_ex.lua:1339 dropping extraSource")
        end

        -- End-to-end TakeDamage checks HP deduction and cancellation
        local hpBefore = foe.HitPoints
        assert(foe:TakeDamage(10.0, 0, { Entity = fly }, 0) == true)
        assert(approxEqual(hpBefore - foe.HitPoints, expected),
            "Expected exact HP loss " .. tostring(expected) .. ", got " .. tostring(hpBefore - foe.HitPoints))

        shouldCancel = true
        local hpBeforeCancel = foe.HitPoints
        assert(foe:TakeDamage(10.0, 0, { Entity = fly }, 0) == false)
        assert(approxEqual(foe.HitPoints, hpBeforeCancel),
            "Later callback returning false must cancel combined Judas+BlueBaby+Samson hit")
    end,
}
