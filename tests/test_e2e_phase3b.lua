-- End-to-end Phase 3B / v1.0.0 integration suite booting real main.lua with ALL
-- 34/34 relic modules (17 Normal + 17 Tainted) under 1.0.12e and Repentance+.
-- Exercises full 34/34 bootstrap, EID/BaseStats/Giantbook awakening, Phase 3B
-- live smoke mechanics (#27, #29-#34), Local Co-op ownership isolation, twin &
-- transformation boundaries (T. Forgotten & T. Jacob), and warm Continue safety.

local T = require("tests.mock_isaac")

local ALL_34_MODULES = {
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
for _, item in ipairs(ALL_34_MODULES) do
    MODULES_TO_CLEAR[#MODULES_TO_CLEAR + 1] = item.path
end

local PHASE3B_CASES = {
    { key = "t_eden", playerTypeName = "PLAYER_EDEN_B", poolName = "POOL_SECRET" },
    { key = "t_lilith", playerTypeName = "PLAYER_LILITH_B", poolName = "POOL_DEVIL" },
    { key = "t_keeper", playerTypeName = "PLAYER_KEEPER_B", poolName = "POOL_SHOP" },
    { key = "t_apollyon", playerTypeName = "PLAYER_APOLLYON_B", poolName = "POOL_PLANETARIUM" },
    { key = "t_forgotten", playerTypeName = "PLAYER_THEFORGOTTEN_B", altPlayerTypeName = "PLAYER_THESOUL_B", poolName = "POOL_CURSE" },
    { key = "t_bethany", playerTypeName = "PLAYER_BETHANY_B", poolName = "POOL_ANGEL" },
    { key = "t_jacob", playerTypeName = "PLAYER_JACOB_B", altPlayerTypeName = "PLAYER_JACOB2_B", poolName = "POOL_DEVIL" },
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
    function eid:getLanguage() return "zh_cn" end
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

local function bootFullMod()
    clearModules()
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local eid = installMockEID()
    require("main")
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return ApexRelics, eid
end

return {
    test_v1_0_0_boots_all_34_modules_eid_and_base_stats = function()
        local apex, eid = bootFullMod()
        assert(apex.Version == "1.0.0", "Expected ApexRelics.Version == '1.0.0', got " .. tostring(apex.Version))
        assert(apex.RepentogonLoaded == true)

        local Registry = apex.Ctx.Registry
        assert(#ALL_34_MODULES == 34, "Expected exactly 34 character modules")
        assert(#Registry.GetAll() == 34, "Expected exactly 34 registry entries")

        local enMap = eid._collectibles["en_us"] or {}
        local cnMap = eid._collectibles["zh_cn"] or {}

        for _, entry in ipairs(ALL_34_MODULES) do
            local modDef = require(entry.path)
            assert(type(modDef) == "table" and modDef.Key == entry.key,
                "Module " .. entry.path .. " must export Key='" .. entry.key .. "'")
            -- Deduplication proves main.lua already registered every single module
            local dup = apex.RegisterRelicModule({ Key = entry.key, Init = function() end })
            assert(dup == false, "Expected main.lua to have already registered '" .. entry.key .. "'")

            local regDef = Registry.GetByKey(entry.key)
            assert(regDef ~= nil and regDef.itemId > 0, "Expected resolved itemId for " .. entry.key)
            assert(enMap[regDef.itemId] ~= nil and enMap[regDef.itemId].desc:find("{{ColorLime}}", 1, true) ~= nil,
                "Expected EN EID entry with green base-stat header for " .. entry.key)
            assert(cnMap[regDef.itemId] ~= nil and cnMap[regDef.itemId].desc:find("{{ColorLime}}", 1, true) ~= nil,
                "Expected CN EID entry with green base-stat header for " .. entry.key)
        end
    end,

    test_phase3b_all_7_relics_awakening_subforms_and_coop_isolation = function()
        for _, tc in ipairs(PHASE3B_CASES) do
            local apex = bootFullMod()
            local Registry = apex.Ctx.Registry
            local PoolManager = apex.Ctx.PoolManager
            local SaveManager = apex.Ctx.SaveManager

            local p1 = T.CreatePlayer(PlayerType[tc.playerTypeName], { controllerIndex = 0 })
            local p2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 1 })
            local def = Registry.GetByKey(tc.key)
            assert(def ~= nil and def.itemId > 0)

            -- Sub-form logical key parity (T. Forgotten/Soul, T. Jacob/Lost Jacob)
            assert(Registry.GetLogicalKey(PlayerType[tc.playerTypeName]) == tc.key)
            if tc.altPlayerTypeName then
                assert(Registry.GetLogicalKey(PlayerType[tc.altPlayerTypeName]) == tc.key)
            end

            -- Spawn owner-locked pedestal for P1 -> P2 is blocked, P1 is allowed
            local ped = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, def.itemId, Vector(300, 260))
            local d = ped:GetData()
            d.ApexIsQ5 = true
            d.ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(p1)
            d.ApexOwnerRelicKey = def.key
            d.ApexRelicId = def.itemId
            assert(PoolManager.IsAllowedOwner(ped, p2) == false, "Co-op P2 must be blocked from P1's " .. tc.key .. " relic")
            assert(PoolManager.IsAllowedOwner(ped, p1) == true, "Owner P1 must be allowed to pick up " .. tc.key .. " relic")

            -- Pickup triggers Giantbook awakening once
            p1:AddCollectible(def.itemId, 0, true)
            assert(#T.GetOverlaysShown() == 1, "Expected Giantbook awakening once for " .. tc.key)
            assert(#T.GetHudTexts() == 1 and T.GetHudTexts()[1].title == def.nameEN)
        end
    end,

    test_phase3b_live_smoke_all_7_mechanics_and_warm_continue = function()
        local apex = bootFullMod()
        local Registry = apex.Ctx.Registry
        local SaveManager = apex.Ctx.SaveManager

        -- #27 T. Eden: hit reroll bullet-clearing data pulse
        T.RegisterCollectibleConfig(501, { Name = "SmokeQ1", Quality = 1, Type = ItemType.ITEM_PASSIVE })
        T.RegisterCollectibleConfig(503, { Name = "SmokeQ3", Quality = 3, Type = ItemType.ITEM_PASSIVE })
        T.SetPoolItems(ItemPoolType.POOL_TREASURE, { 503 })
        local eden = T.CreatePlayer(PlayerType.PLAYER_EDEN_B, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        eden:AddCollectible(Registry.GetByKey("t_eden").itemId, 0, true)
        eden:AddCollectible(501, 0, true, ItemPoolType.POOL_TREASURE)
        local edenProj = T.SpawnProjectile(Vector(420, 280), Vector(-2, 0), nil)
        local foe = T.AddEnemy(EntityType.ENTITY_GAPER, 0, Vector(260, 280), 200)
        local sim = RegisterMod("SmokeEden", 1)
        sim:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.LATE, function(_, ent)
            if ent == eden then
                eden:RemoveCollectible(501)
                Game():GetItemPool():GetCollectible(ItemPoolType.POOL_TREASURE, true, 700, 501)
            end
        end, EntityType.ENTITY_PLAYER)
        eden:TakeDamage(1, 0, EntityRef(foe), 0)
        assert(not edenProj:Exists(), "Smoke #27: T. Eden hit reroll must clear enemy projectiles")

        -- #29 T. Lilith: Gello whip scales damage
        local lilith = T.CreatePlayer(PlayerType.PLAYER_LILITH_B, { controllerIndex = 1 })
        lilith:AddCollectible(Registry.GetByKey("t_lilith").itemId, 0, true)
        local gello = T.SpawnFamiliar(FamiliarVariant.UMBILICAL_BABY, 0, Vector(260, 280), lilith)
        foe:TakeDamage(10, 0, EntityRef(gello), 0)
        assert(foe._lastDamageAmount > 10.5, "Smoke #29: Gello whip must scale damage")

        -- #30 T. Keeper: paid shop purchase records compounding purchaseCount
        local keeper = T.CreatePlayer(PlayerType.PLAYER_KEEPER_B, { controllerIndex = 2, coins = 30 })
        keeper:AddCollectible(Registry.GetByKey("t_keeper").itemId, 0, true)
        local shopPk = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 503, Vector(300, 260), { price = 15 })
        T.TriggerShopPurchase(shopPk, keeper, 15)
        assert(SaveManager.GetRelicData(keeper, "t_keeper").purchaseCount == 1, "Smoke #30: purchase must compound")

        -- #31 T. Apollyon: Abyss Q3 spawns 2 mutated locusts
        local apol = T.CreatePlayer(PlayerType.PLAYER_APOLLYON_B, { controllerIndex = 3 })
        apol:AddCollectible(Registry.GetByKey("t_apollyon").itemId, 0, true)
        local abPed = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, 503, Vector(330, 260))
        T.FireCallback(ModCallbacks.MC_PRE_USE_ITEM, CollectibleType.COLLECTIBLE_ABYSS, CollectibleType.COLLECTIBLE_ABYSS, apol:GetCollectibleRNG(CollectibleType.COLLECTIBLE_ABYSS), apol, 0, ActiveSlot.SLOT_POCKET, 0)
        T.TriggerPickupVoidedAbyss(abPed)
        T.SpawnFamiliar(FamiliarVariant.ABYSS_LOCUST, 503, abPed.Position, apol)
        assert(#Isaac.FindByType(EntityType.ENTITY_FAMILIAR, FamiliarVariant.ABYSS_LOCUST) == 2, "Smoke #31: Q3 Abyss must yield 2 mutated locusts")

        -- #32 T. Forgotten: twin throw boosts velocity
        local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL_B, { controllerIndex = 4 })
        local body = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN_B, { controllerIndex = 4, boneHearts = 3, hearts = 0, maxHearts = 0 })
        soul:SetOtherTwin(body)
        body:SetOtherTwin(soul)
        body:AddCollectible(Registry.GetByKey("t_forgotten").itemId, 0, true)
        soul:SetHeldEntity(body)
        local v = T.TriggerEntityThrow(soul, body, Vector(10, 0))
        assert(v.X > 15.0, "Smoke #32: T. Forgotten twin throw must boost launch velocity")

        -- #33 T. Bethany: new room heals item wisp and grants shimmer ward
        local beth = T.CreatePlayer(PlayerType.PLAYER_BETHANY_B, { controllerIndex = 5 })
        beth:AddCollectible(Registry.GetByKey("t_bethany").itemId, 0, true)
        local wisp = beth:AddItemWisp(CollectibleType.COLLECTIBLE_SPOON_BENDER, beth.Position)
        wisp.HitPoints = 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        assert(wisp.HitPoints == 4, "Smoke #33: new room must heal Lemegeton item wisp")

        -- #34 T. Jacob: once-per-floor Chain Parry blocks Dark Esau transformation
        local jacob = T.CreatePlayer(PlayerType.PLAYER_JACOB_B, { controllerIndex = 6 })
        jacob:AddCollectible(Registry.GetByKey("t_jacob").itemId, 0, true)
        local esau = T.SpawnDarkEsau(Vector(340, 280), { velocity = Vector(-10, 0) })
        assert(T.TriggerPlayerCollision(jacob, esau, false) == true, "Smoke #34: Chain Parry must ignore Dark Esau collision")

        -- Warm Continue cycle runs cleanly with zero errors across all 34 modules
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        T.FireCallback(ModCallbacks.MC_POST_NEW_LEVEL)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, keeper)
        T.FireCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, nil, jacob)
    end,
}
