local T = require("tests.mock_isaac")

local CORE_MODULES = {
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
    "scripts.items.normal.01_isaac",
    "scripts.items.normal.02_magdalene",
    "scripts.items.normal.03_cain",
    "scripts.items.normal.04_judas",
    "scripts.items.normal.05_bluebaby",
    "scripts.items.normal.06_eve",
    "scripts.items.normal.07_samson",
    "scripts.items.normal.08_azazel",
    "scripts.items.normal.09_lazarus",
    "scripts.items.normal.10_eden",
    "scripts.items.normal.11_lost",
    "scripts.items.normal.12_lilith",
    "scripts.items.normal.13_keeper",
    "scripts.items.normal.14_apollyon",
    "scripts.items.normal.15_forgotten",
    "scripts.items.normal.16_bethany",
    "scripts.items.normal.17_jacob_esau",
    "scripts.items.tainted.18_t_isaac",
    "scripts.items.tainted.19_t_magdalene",
    "scripts.items.tainted.20_t_cain",
    "scripts.items.tainted.21_t_judas",
    "scripts.items.tainted.22_t_bluebaby",
    "scripts.items.tainted.23_t_eve",
    "scripts.items.tainted.24_t_samson",
    "scripts.items.tainted.25_t_azazel",
    "scripts.items.tainted.26_t_lazarus",
    "scripts.items.tainted.27_t_eden",
    "scripts.items.tainted.28_t_lost",
    "scripts.items.tainted.29_t_lilith",
    "scripts.items.tainted.30_t_keeper",
    "scripts.items.tainted.31_t_apollyon",
    "scripts.items.tainted.32_t_forgotten",
    "scripts.items.tainted.33_t_bethany",
    "scripts.items.tainted.34_t_jacob",
}

local function clearModules()
    for _, name in ipairs(CORE_MODULES) do
        package.loaded[name] = nil
    end
    _G.ApexRelics = nil
end

local function resetEnv(repentogonVal)
    clearModules()
    _G.EID = nil
    _G.ModConfigMenu = nil
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    _G.REPENTOGON = repentogonVal

    local recordedCallbacks = {}
    local origRegisterMod = _G.RegisterMod
    _G.RegisterMod = function(name, apiVersion)
        local mod = origRegisterMod(name, apiVersion)
        local origAdd = mod.AddCallback
        function mod:AddCallback(callbackId, fn, param)
            table.insert(recordedCallbacks, {
                callbackId = callbackId,
                fn = fn,
                param = param,
            })
            return origAdd(self, callbackId, fn, param)
        end
        return mod
    end

    return recordedCallbacks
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

local function installMockMCM()
    local mcm = {
        OptionType = {
            BOOLEAN = 2,
            NUMBER = 3,
        },
        _settings = {},
    }
    function mcm.RemoveCategory(category)
        mcm._settings[category] = nil
    end
    function mcm.AddSetting(category, subcategory, setting)
        mcm._settings[category] = mcm._settings[category] or {}
        table.insert(mcm._settings[category], {
            subcategory = subcategory,
            setting = setting,
        })
    end
    _G.ModConfigMenu = mcm
    return mcm
end

local function assertMissingRepentogonPath(repentogonVal)
    local callbacks = resetEnv(repentogonVal)
    local rendered = {}
    Isaac.RenderText = function(text, x, y, r, g, b, a)
        table.insert(rendered, { text = text, x = x, y = y, r = r, g = g, b = b, a = a })
    end

    local ok, err = pcall(require, "main")
    assert(ok, "Expected main.lua to load without throwing when REPENTOGON=" .. tostring(repentogonVal) .. ": " .. tostring(err))
    assert(ApexRelics ~= nil, "Expected global ApexRelics namespace")
    assert(ApexRelics.Mod ~= nil, "Expected ApexRelics.Mod")
    assert(ApexRelics.Version == "1.0.0", "Expected ApexRelics.Version == '1.0.0'")
    assert(ApexRelics.RepentogonLoaded == false, "Expected ApexRelics.RepentogonLoaded == false")
    assert(ApexRelics.Ctx == nil, "Expected ApexRelics.Ctx == nil without REPENTOGON")

    assert(#callbacks == 1, "Expected only MC_POST_RENDER warning callback when REPENTOGON is missing, got " .. tostring(#callbacks))
    assert(callbacks[1].callbackId == ModCallbacks.MC_POST_RENDER, "Expected MC_POST_RENDER to be registered")

    T.FireCallback(ModCallbacks.MC_POST_RENDER)
    assert(#rendered >= 1, "Expected MC_POST_RENDER to draw warning text")

    local parts = {}
    for _, call in ipairs(rendered) do
        table.insert(parts, call.text)
    end
    local combined = table.concat(parts, " ")
    assert(combined == "Apex Relics requires REPENTOGON (1.0.12e for Repentance 1.7.9b, or REPENTOGON Launcher for Repentance+).",
        "Unexpected missing-REPENTOGON message: " .. combined)
    assert(combined:find("REPENTOGON", 1, true) ~= nil, "Expected REPENTOGON in message")
    assert(combined:find("1.0.12e", 1, true) ~= nil, "Expected 1.0.12e in message")
    assert(combined:find("Repentance+", 1, true) ~= nil, "Expected Repentance+ in message")

    local initCalls = 0
    local registered = ApexRelics.RegisterRelicModule({
        Key = "dummy",
        Init = function()
            initCalls = initCalls + 1
        end,
    })
    assert(registered == false and initCalls == 0, "Expected RegisterRelicModule to no-op when REPENTOGON is missing")
end

return {
    test_missing_repentogon_nil_skips_core_and_renders_warning = function()
        assertMissingRepentogonPath(nil)
    end,

    test_missing_repentogon_false_skips_core_and_renders_warning = function()
        assertMissingRepentogonPath(false)
    end,

    test_bootstrap_initializes_all_core_modules_in_order = function()
        local callbacks = resetEnv(true)
        local order = {}

        local Registry = require("scripts.core.registry")
        local origResolve = Registry.ResolveItemIds
        Registry.ResolveItemIds = function(...)
            table.insert(order, "Registry.ResolveItemIds")
            return origResolve(...)
        end

        local SaveManager = require("scripts.core.save_manager")
        local origSaveInit = SaveManager.Init
        SaveManager.Init = function(...)
            table.insert(order, "SaveManager.Init")
            return origSaveInit(...)
        end

        local BaseStats = require("scripts.core.base_stats")
        local origBaseStatsInit = BaseStats.Init
        BaseStats.Init = function(...)
            table.insert(order, "BaseStats.Init")
            return origBaseStatsInit(...)
        end

        local Q5Vfx = require("scripts.core.q5_vfx")
        local origVfxInit = Q5Vfx.Init
        Q5Vfx.Init = function(...)
            table.insert(order, "Q5Vfx.Init")
            return origVfxInit(...)
        end

        local PoolManager = require("scripts.core.pool_manager")
        local origPoolInit = PoolManager.Init
        PoolManager.Init = function(...)
            table.insert(order, "PoolManager.Init")
            return origPoolInit(...)
        end

        local AltarManager = require("scripts.core.altar_manager")
        local origAltarInit = AltarManager.Init
        AltarManager.Init = function(...)
            table.insert(order, "AltarManager.Init")
            return origAltarInit(...)
        end

        local EIDIntegration = require("scripts.core.eid_integration")
        local origEidInit = EIDIntegration.Init
        EIDIntegration.Init = function(...)
            table.insert(order, "EIDIntegration.Init")
            return origEidInit(...)
        end

        local MCMConfig = require("scripts.core.mcm_config")
        local origMcmInit = MCMConfig.Init
        MCMConfig.Init = function(...)
            table.insert(order, "MCMConfig.Init")
            return origMcmInit(...)
        end

        require("main")

        local expectedOrder = {
            "Registry.ResolveItemIds",
            "SaveManager.Init",
            "BaseStats.Init",
            "Q5Vfx.Init",
            "PoolManager.Init",
            "AltarManager.Init",
            "EIDIntegration.Init",
            "MCMConfig.Init",
        }
        assert(#order == #expectedOrder, "Expected " .. #expectedOrder .. " init steps, got " .. #order)
        for i, name in ipairs(expectedOrder) do
            assert(order[i] == name, "Init step " .. i .. " expected " .. name .. ", got " .. tostring(order[i]))
        end

        assert(ApexRelics ~= nil, "Expected global ApexRelics")
        assert(ApexRelics.Mod ~= nil, "Expected ApexRelics.Mod")
        assert(ApexRelics.Version == "1.0.0", "Expected ApexRelics.Version == '1.0.0'")
        assert(ApexRelics.RepentogonLoaded == true, "Expected ApexRelics.RepentogonLoaded == true")
        assert(type(ApexRelics.Ctx) == "table", "Expected ApexRelics.Ctx table")
        assert(ApexRelics.Ctx.Compat == require("scripts.core.compat"), "Expected Ctx.Compat")
        assert(ApexRelics.Ctx.Registry == Registry, "Expected Ctx.Registry")
        assert(ApexRelics.Ctx.SaveManager == SaveManager, "Expected Ctx.SaveManager")
        assert(ApexRelics.Ctx.Q5Vfx == Q5Vfx, "Expected Ctx.Q5Vfx")
        assert(type(ApexRelics.RegisterRelicModule) == "function", "Expected RegisterRelicModule function")

        for _, def in ipairs(Registry.GetAll()) do
            assert(def.itemId > 0, "Expected resolved item ID for " .. def.key)
        end
        assert(#callbacks > 0, "Expected core callbacks to be registered")
    end,

    test_bootstrap_initializes_eid_and_mcm_when_present = function()
        resetEnv(true)
        local eid = installMockEID()
        local mcm = installMockMCM()

        require("main")

        assert(eid._icons["Quality5"] ~= nil, "Expected EID Quality5 icon registered")
        assert(eid._icons["ApexQ5"] ~= nil, "Expected EID ApexQ5 icon registered")
        assert(eid._modifiers["ApexRelicsQuality5"] ~= nil, "Expected EID Quality5 modifier registered")
        assert(eid._modifiers["ApexRelicsAltarCost"] ~= nil, "Expected EID altar cost modifier registered")
        local enMap = eid._collectibles["en_us"] or {}
        local cnMap = eid._collectibles["zh_cn"] or {}
        for _, def in ipairs(ApexRelics.Ctx.Registry.GetAll()) do
            assert(enMap[def.itemId] ~= nil, "Missing EN EID entry for " .. def.key)
            assert(cnMap[def.itemId] ~= nil, "Missing CN EID entry for " .. def.key)
        end

        local mcmEntries = mcm._settings["Apex Relics"]
        assert(mcmEntries ~= nil and #mcmEntries == 3, "Expected 3 MCM settings under 'Apex Relics'")
    end,

    test_bootstrap_wires_pool_pickup_awakening_without_altar_sfx = function()
        resetEnv(true)
        require("main")
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        local genesis = ApexRelics.Ctx.Registry.GetByKey("isaac")
        player:AddCollectible(genesis.itemId, 0, true)

        local awakenSfx = Isaac.GetSoundIdByName("ApexRelicAwakenSfx")
        local altarSfx = Isaac.GetSoundIdByName("ApexAltarPaySfx")
        local sfx = T.GetSfxPlayed()
        assert(#sfx == 1 and sfx[1].id == awakenSfx, "Expected only ApexRelicAwakenSfx on natural Q5 pickup")
        assert(sfx[1].id ~= altarSfx, "Did not expect ApexAltarPaySfx on natural pickup")
        assert(#T.GetOverlaysShown() == 1, "Expected Giantbook overlay on first natural Q5 pickup")
        assert(#T.GetHudTexts() == 1 and T.GetHudTexts()[1].title == genesis.nameEN, "Expected HUD banner for relic")
    end,

    test_bootstrap_wires_altar_purchase_sfx_and_awakening_once = function()
        resetEnv(true)
        require("main")
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local AltarManager = require("scripts.core.altar_manager")
        local SaveManager = ApexRelics.Ctx.SaveManager
        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { hearts = 6, maxHearts = 6 })
        local genesis = ApexRelics.Ctx.Registry.GetByKey("isaac")
        local altar = T.SpawnPickup(PickupVariant.PICKUP_COLLECTIBLE, genesis.itemId, Vector(240, 220))
        local data = altar:GetData()
        data.ApexIsAltar = true
        data.ApexIsQ5 = true
        data.ApexOwnerSlotKey = SaveManager.GetPlayerSlotKey(player)
        data.ApexOwnerRelicKey = genesis.key
        data.ApexRelicId = genesis.itemId
        data.ApexAltarPaid = false

        local purchased = AltarManager.TryPurchaseAltar(altar, player)
        assert(purchased == true, "Expected altar purchase to succeed")

        local awakenSfx = Isaac.GetSoundIdByName("ApexRelicAwakenSfx")
        local altarSfx = Isaac.GetSoundIdByName("ApexAltarPaySfx")
        local sfx = T.GetSfxPlayed()
        local altarCount = 0
        local awakenCount = 0
        for _, entry in ipairs(sfx) do
            if entry.id == altarSfx then altarCount = altarCount + 1 end
            if entry.id == awakenSfx then awakenCount = awakenCount + 1 end
        end
        assert(altarCount == 1, "Expected ApexAltarPaySfx to play exactly once on altar purchase, got " .. altarCount)
        assert(awakenCount == 1, "Expected ApexRelicAwakenSfx to play exactly once on altar purchase, got " .. awakenCount)
        assert(#T.GetOverlaysShown() == 1, "Expected Giantbook overlay once on altar purchase")
        assert(#T.GetHudTexts() == 1 and T.GetHudTexts()[1].title == genesis.nameEN, "Expected HUD banner once on altar purchase")
    end,

    test_register_relic_module_passes_ctx_and_deduplicates = function()
        resetEnv(true)
        require("main")

        local received = {}
        local callsA = 0
        local ok1 = ApexRelics.RegisterRelicModule({
            Key = "dummy_relic_a",
            Init = function(mod, ctx)
                callsA = callsA + 1
                received.mod = mod
                received.ctx = ctx
            end,
        })
        assert(ok1 == true, "Expected first registration of 'dummy_relic_a' to succeed")
        assert(callsA == 1, "Expected Init called once")
        assert(received.mod == ApexRelics.Mod, "Expected ApexRelics.Mod passed to Init")
        assert(received.ctx == ApexRelics.Ctx, "Expected ApexRelics.Ctx passed to Init")
        assert(received.ctx.Compat ~= nil and received.ctx.Registry ~= nil and received.ctx.SaveManager ~= nil and received.ctx.Q5Vfx ~= nil,
            "Expected ctx to expose Compat, Registry, SaveManager, and Q5Vfx")

        local callsADup = 0
        local okDup = ApexRelics.RegisterRelicModule({
            Key = "dummy_relic_a",
            Init = function()
                callsADup = callsADup + 1
            end,
        })
        assert(okDup == false, "Expected duplicate registration of 'dummy_relic_a' to return false")
        assert(callsA == 1 and callsADup == 0, "Expected duplicate Key not to re-run Init")

        local callsB = 0
        local okB = ApexRelics.RegisterRelicModule({
            Key = "dummy_relic_b",
            Init = function()
                callsB = callsB + 1
            end,
        })
        assert(okB == true and callsB == 1, "Expected distinct key 'dummy_relic_b' to register independently")
    end,

    test_register_relic_module_guards_invalid_and_throwing_modules = function()
        resetEnv(true)
        require("main")

        assert(ApexRelics.RegisterRelicModule(nil) == false)
        assert(ApexRelics.RegisterRelicModule("not-a-table") == false)
        assert(ApexRelics.RegisterRelicModule({}) == false)
        assert(ApexRelics.RegisterRelicModule({ Key = "", Init = function() end }) == false)
        assert(ApexRelics.RegisterRelicModule({ Key = "dummy_invalid_module" }) == false)

        local okFail, failRet = pcall(ApexRelics.RegisterRelicModule, {
            Key = "dummy_invalid_module",
            Init = function()
                error("boom")
            end,
        })
        assert(okFail == true and failRet == false, "Expected throwing Init to be caught and return false")

        local retryCalls = 0
        local okRetry = ApexRelics.RegisterRelicModule({
            Key = "dummy_invalid_module",
            Init = function()
                retryCalls = retryCalls + 1
            end,
        })
        assert(okRetry == true and retryCalls == 1, "Expected failed registration not to block a subsequent valid retry")
    end,
}
