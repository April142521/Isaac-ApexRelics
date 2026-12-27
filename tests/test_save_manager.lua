local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function setupSaveManager(profile, existingMod)
    local mod = existingMod or RegisterMod("ApexRelicsSaveTest", 1)
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    return SaveManager, mod
end

return {
    ["fresh run resets runState while preserving default and customized config"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager, mod = setupSaveManager()

        local cfg = SaveManager.GetConfig()
        assert(cfg.pityAltarEnabled == true)
        assert(cfg.spawnRatePreset == "standard")
        assert(cfg.giantbookEnabled == true)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)
        SaveManager.MarkRelicSpawned(slot)
        SaveManager.MarkRelicCollected(slot)
        SaveManager.MarkAltarSpawned()
        local relicData = SaveManager.GetRelicData(p1, "isaac")
        relicData.rerollCount = 5

        cfg.pityAltarEnabled = false
        cfg.spawnRatePreset = "high"
        cfg.giantbookEnabled = false
        SaveManager.Save()

        -- Fresh run resets run state while keeping persisted config
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        assert(SaveManager.HasRelicCollected(slot) == false)
        assert(SaveManager.HasAltarSpawned() == false)
        assert(next(SaveManager.GetRunState().players) == nil)

        local cfgAfter = SaveManager.GetConfig()
        assert(cfgAfter.pityAltarEnabled == false)
        assert(cfgAfter.spawnRatePreset == "high")
        assert(cfgAfter.giantbookEnabled == false)

        -- Simulated restart into fresh run still preserves saved config
        local SaveManager2 = loadFresh("scripts.core.save_manager")
        local mod2 = RegisterMod("ApexRelicsSaveTest", 1)
        assert(mod2:HasData() == true)
        SaveManager2.Init(mod2)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local cfgRestart = SaveManager2.GetConfig()
        assert(cfgRestart.pityAltarEnabled == false)
        assert(cfgRestart.spawnRatePreset == "high")
        assert(cfgRestart.giantbookEnabled == false)
        assert(SaveManager2.HasAltarSpawned() == false)
        assert(SaveManager2.HasRelicSpawned(slot) == false)
        assert(mod.Name == mod2.Name)
    end,

    ["continue restores spawned, collected, altarSpawned, and nested relicData across reload"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Compat = loadFresh("scripts.core.compat")
        local SaveManager, mod = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_THELOST, { controllerIndex = 1 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local slot2 = SaveManager.GetPlayerSlotKey(p2)

        SaveManager.GetConfig().spawnRatePreset = "low"
        SaveManager.MarkRelicSpawned(slot1)
        SaveManager.MarkRelicCollected(slot1)
        SaveManager.MarkRelicSpawned(slot2)
        SaveManager.MarkAltarSpawned()

        local p1Data = SaveManager.GetRelicData(p1, "isaac")
        p1Data.imprinted = { [105] = true, count = 3 }
        p1Data.notes = "Genesis active"
        local p2Data = SaveManager.GetRelicData(p2, "lost")
        p2Data.charges = 2

        -- Exit with shouldSave = true
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local raw = mod:LoadData()
        local env = Compat.DecodeJSON(raw)
        assert(type(env) == "table" and env.schema == 1)

        -- Simulate fresh Lua state / reload using same modData store
        local modReloaded = RegisterMod("ApexRelicsSaveTest", 1)
        local SaveManager2 = loadFresh("scripts.core.save_manager")
        SaveManager2.Init(modReloaded)
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        assert(SaveManager2.GetConfig().spawnRatePreset == "low")
        assert(SaveManager2.HasRelicSpawned(slot1) == true)
        assert(SaveManager2.HasRelicCollected(slot1) == true)
        assert(SaveManager2.HasRelicSpawned(slot2) == true)
        assert(SaveManager2.HasRelicCollected(slot2) == false)
        assert(SaveManager2.HasAltarSpawned() == true)

        local restoredP1 = SaveManager2.GetRelicData(p1, "isaac")
        assert(restoredP1.notes == "Genesis active")
        assert(restoredP1.imprinted.count == 3)
        assert(restoredP1.imprinted["105"] == true or restoredP1.imprinted[105] == true)
        assert(SaveManager2.GetRelicData(p2, "lost").charges == 2)

        -- Non-saving exit (shouldSave = false) preserves config but clears runState on disk
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, false)
        local SaveManager3 = loadFresh("scripts.core.save_manager")
        SaveManager3.Init(RegisterMod("ApexRelicsSaveTest", 1))
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        assert(SaveManager3.GetConfig().spawnRatePreset == "low")
        assert(SaveManager3.HasRelicSpawned(slot1) == false)
        assert(SaveManager3.HasRelicCollected(slot1) == false)
        assert(SaveManager3.HasAltarSpawned() == false)
    end,

    ["corrupt, empty, truncated, or wrong-schema save data recovers gracefully"] = function()
        local badPayloads = {
            "",
            "   \n\t ",
            "{broken json",
            '{"schema":1,"config":{"pityAltarEnabled":false',
            "[]",
            "12345",
            "null",
            "{}",
            '{"schema":999,"config":{"pityAltarEnabled":false,"spawnRatePreset":"high"},"run":{"altarSpawned":true}}',
            '{"schema":1,"config":{"pityAltarEnabled":"yes","spawnRatePreset":"ultra","giantbookEnabled":1},"run":{"altarSpawned":"true","players":"oops"}}',
            '{"schema":1,"config":{},"run":{"altarSpawned":false,"players":{"p0":"bad"}}}',
        }

        for _, payload in ipairs(badPayloads) do
            T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
            local mod = RegisterMod("ApexRelicsSaveTest", 1)
            mod:SaveData(payload)

            local SaveManager = loadFresh("scripts.core.save_manager")
            local okInit, errInit = pcall(SaveManager.Init, mod)
            assert(okInit, "Init threw on payload [" .. payload .. "]: " .. tostring(errInit))

            local okStart, errStart = pcall(T.FireCallback, ModCallbacks.MC_POST_GAME_STARTED, nil, true)
            assert(okStart, "MC_POST_GAME_STARTED threw on payload [" .. payload .. "]: " .. tostring(errStart))

            local cfg = SaveManager.GetConfig()
            assert(cfg.pityAltarEnabled == true, "Expected default pityAltarEnabled on payload: " .. payload)
            assert(cfg.spawnRatePreset == "standard", "Expected default spawnRatePreset on payload: " .. payload)
            assert(cfg.giantbookEnabled == true, "Expected default giantbookEnabled on payload: " .. payload)

            local run = SaveManager.GetRunState()
            assert(run.altarSpawned == false, "Expected default altarSpawned on payload: " .. payload)
            assert(type(run.players) == "table" and next(run.players) == nil, "Expected empty players on payload: " .. payload)
        end
    end,

    ["Glowing Hourglass rolls back room-scoped runState mutations while preserving config"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)
        SaveManager.GetRelicData(p1, "isaac").stacks = 1
        SaveManager.GetConfig().giantbookEnabled = true

        -- Save slot 0 snapshot before room mutations
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)

        SaveManager.MarkRelicSpawned(slot)
        SaveManager.MarkAltarSpawned()
        SaveManager.GetRelicData(p1, "isaac").stacks = 9
        SaveManager.GetConfig().giantbookEnabled = false

        assert(SaveManager.HasRelicSpawned(slot) == true)
        assert(SaveManager.HasAltarSpawned() == true)
        assert(SaveManager.GetRelicData(p1, "isaac").stacks == 9)

        -- Rewind slot 0 rolls back runState but preserves config
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        assert(SaveManager.HasAltarSpawned() == false)
        assert(SaveManager.GetRelicData(p1, "isaac").stacks == 1)
        assert(SaveManager.GetConfig().giantbookEnabled == false)

        -- Repeated load from same snapshot remains isolated after further mutations
        SaveManager.MarkRelicSpawned(slot)
        SaveManager.GetRelicData(p1, "isaac").stacks = 42
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        assert(SaveManager.GetRelicData(p1, "isaac").stacks == 1)

        -- Separate slot 1 snapshot does not clobber slot 0
        SaveManager.MarkRelicSpawned(slot)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 1)
        SaveManager.MarkAltarSpawned()
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 1)
        assert(SaveManager.HasRelicSpawned(slot) == true)
        assert(SaveManager.HasAltarSpawned() == false)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasRelicSpawned(slot) == false)
        assert(SaveManager.HasAltarSpawned() == false)

        -- Nil slot defaults to slot 0
        SaveManager.MarkAltarSpawned()
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, nil)
        SaveManager.MarkRelicSpawned(slot)
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, nil)
        assert(SaveManager.HasAltarSpawned() == true)
        assert(SaveManager.HasRelicSpawned(slot) == false)

        -- Loading an unrecorded slot safely no-ops
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 9)
        assert(SaveManager.HasAltarSpawned() == true)
    end,

    ["MC_POST_NEW_ROOM fallback refreshes across rooms until explicit Hourglass save owns slot 0"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local slot = SaveManager.GetPlayerSlotKey(p1)

        -- Room 1 entry (fallback snapshot), then collect relic in Room 1
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        SaveManager.MarkRelicCollected(slot)

        -- Room 2 entry refreshes fallback snapshot; mutate Room 2 then rewind
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)
        SaveManager.MarkAltarSpawned()
        assert(SaveManager.HasRelicCollected(slot) == true)
        assert(SaveManager.HasAltarSpawned() == true)

        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasAltarSpawned() == false, "Fallback rewind must roll back Room 2 altarSpawned")
        assert(SaveManager.HasRelicCollected(slot) == true, "Fallback rewind must preserve Room 1 collected state")
        assert(SaveManager.HasRelicSpawned(slot) == true, "Fallback rewind must preserve Room 1 spawned state")

        -- Once explicit MC_POST_GLOWING_HOURGLASS_SAVE(0) runs, later MC_POST_NEW_ROOM must not clobber slot 0
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)
        SaveManager.MarkAltarSpawned()
        T.FireCallback(ModCallbacks.MC_POST_NEW_ROOM)

        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasAltarSpawned() == false, "Explicit Hourglass slot 0 must not be clobbered by MC_POST_NEW_ROOM")
        assert(SaveManager.HasRelicCollected(slot) == true)
    end,

    ["R Key resets spawned and altarSpawned for uncollected players while keeping collected players locked"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager, mod = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local otherListenerCalled = false
        mod:AddCallback(ModCallbacks.MC_USE_ITEM, function()
            otherListenerCalled = true
        end, CollectibleType.COLLECTIBLE_R_KEY)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local p2 = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 1 })
        local slot1 = SaveManager.GetPlayerSlotKey(p1)
        local slot2 = SaveManager.GetPlayerSlotKey(p2)

        SaveManager.MarkRelicSpawned(slot1)
        SaveManager.MarkRelicCollected(slot1)
        SaveManager.GetRelicData(p1, "isaac").rerolls = 4

        SaveManager.MarkRelicSpawned(slot2)
        SaveManager.MarkAltarSpawned()

        -- Save a pre-R-Key Hourglass snapshot; R Key must clear it
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)

        p1:UseActiveItem(CollectibleType.COLLECTIBLE_R_KEY)

        assert(otherListenerCalled == true, "R Key handler must not suppress subsequent MC_USE_ITEM listeners")
        assert(SaveManager.HasAltarSpawned() == false)
        assert(SaveManager.HasRelicCollected(slot1) == true)
        assert(SaveManager.HasRelicSpawned(slot1) == true)
        assert(SaveManager.GetRelicData(p1, "isaac").rerolls == 4)
        assert(SaveManager.HasRelicCollected(slot2) == false)
        assert(SaveManager.HasRelicSpawned(slot2) == false)

        -- Stale pre-R-Key Hourglass snapshot must not restore old altarSpawned / p2 spawned flags
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.HasAltarSpawned() == false)
        assert(SaveManager.HasRelicSpawned(slot2) == false)
    end,

    ["GetPlayerSlotKey unifies twins and sub-forms, separates co-op players, and survives Clicker"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        -- Jacob & Esau sharing controller 0
        local jacob = T.CreatePlayer(PlayerType.PLAYER_JACOB, { controllerIndex = 0 })
        local esau = T.CreatePlayer(PlayerType.PLAYER_ESAU, { controllerIndex = 0 })
        jacob._otherTwin = esau
        esau._otherTwin = jacob
        assert(SaveManager.GetPlayerSlotKey(jacob) == SaveManager.GetPlayerSlotKey(esau))

        -- Jacob & Esau linked via _otherTwin even if mock left distinct controller indices
        local jacobLinked = T.CreatePlayer(PlayerType.PLAYER_JACOB, { controllerIndex = 2 })
        local esauLinked = T.CreatePlayer(PlayerType.PLAYER_ESAU, { controllerIndex = 3 })
        jacobLinked._otherTwin = esauLinked
        esauLinked._otherTwin = jacobLinked
        assert(SaveManager.GetPlayerSlotKey(jacobLinked) == SaveManager.GetPlayerSlotKey(esauLinked))
        assert(SaveManager.GetPlayerSlotKey(jacob) ~= SaveManager.GetPlayerSlotKey(jacobLinked))

        -- Forgotten & Soul, Lazarus & Lazarus Risen, T. Lazarus A & B, T. Forgotten & T. Soul
        local subFormPairs = {
            { PlayerType.PLAYER_THEFORGOTTEN, PlayerType.PLAYER_THESOUL, 4, true },
            { PlayerType.PLAYER_LAZARUS, PlayerType.PLAYER_LAZARUS2, 5, false },
            { PlayerType.PLAYER_LAZARUS_B, PlayerType.PLAYER_LAZARUS2_B, 6, false },
            { PlayerType.PLAYER_THEFORGOTTEN_B, PlayerType.PLAYER_THESOUL_B, 7, false },
        }
        for _, spec in ipairs(subFormPairs) do
            local a = T.CreatePlayer(spec[1], { controllerIndex = spec[3] })
            local b = T.CreatePlayer(spec[2], { controllerIndex = spec[3] })
            if spec[4] then
                a._subPlayer = b
                b._subPlayer = a
            else
                a._otherTwin = b
                b._otherTwin = a
            end
            assert(SaveManager.GetPlayerSlotKey(a) == SaveManager.GetPlayerSlotKey(b))
        end

        -- Two separate Local Co-op Isaacs resolve to distinct slotKeys
        local coopP1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 10 })
        local coopP2 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 11 })
        local key1 = SaveManager.GetPlayerSlotKey(coopP1)
        local key2 = SaveManager.GetPlayerSlotKey(coopP2)
        assert(key1 ~= key2)

        -- Mark P1 collected, then simulate Clicker changing Isaac -> Magdalene
        SaveManager.MarkRelicCollected(key1)
        SaveManager.GetRelicData(coopP1, "isaac").marker = "kept"
        coopP1:ChangePlayerType(PlayerType.PLAYER_MAGDALENE)
        local key1After = SaveManager.GetPlayerSlotKey(coopP1)
        assert(key1After == key1, "Clicker must preserve player slotKey")
        assert(SaveManager.HasRelicCollected(key1After) == true)
        assert(SaveManager.HasRelicSpawned(key1After) == true)
        assert(SaveManager.GetRelicData(coopP1, "isaac").marker == "kept")
        assert(SaveManager.HasRelicCollected(key2) == false)

        -- Read-only queries do not allocate player slots; nil player returns nil
        assert(SaveManager.GetPlayerSlotKey(nil) == nil)
        assert(SaveManager.HasRelicSpawned("p99") == false)
        assert(SaveManager.HasRelicCollected("p99") == false)
        assert(SaveManager.GetRunState().players["p99"] == nil)
    end,

    ["Init is idempotent on the same mod and handles fallback players safely"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local mod = RegisterMod("ApexRelicsSaveTest", 1)
        local SaveManager = loadFresh("scripts.core.save_manager")
        SaveManager.Init(mod)
        SaveManager.Init(mod)

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
        local p = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        SaveManager.MarkRelicSpawned(SaveManager.GetPlayerSlotKey(p))
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        assert(mod:HasData() == true)

        -- Minimal mock player with only GetControllerIndex()
        local minimalPlayer = {
            GetPlayerType = function() return PlayerType.PLAYER_ISAAC end,
            GetControllerIndex = function() return 4 end,
        }
        assert(SaveManager.GetPlayerSlotKey(minimalPlayer) == "p4")

        -- Player with no controller index falls back deterministically
        local seedOnly = {
            GetPlayerType = function() return PlayerType.PLAYER_ISAAC end,
            InitSeed = 777,
        }
        assert(SaveManager.GetPlayerSlotKey(seedOnly) == "s777")

        local bare = {
            GetPlayerType = function() return PlayerType.PLAYER_MAGDALENE end,
        }
        assert(SaveManager.GetPlayerSlotKey(bare) == "k:magdalene")
    end,

    ["unpaidAltars and naturalPedestals persist across Save and Continue, roll back on Hourglass, sanitize, and reset on R Key"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local SaveManager, mod = setupSaveManager()
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)

        local p1 = T.CreatePlayer(PlayerType.PLAYER_ISAAC, { controllerIndex = 0 })
        local run = SaveManager.GetRunState()
        run.unpaidAltars["5001"] = { slotKey = "p0", relicKey = "isaac", itemId = 733 }
        run.naturalPedestals["6001"] = { slotKey = "p0", relicKey = "isaac", itemId = 733 }

        -- Glowing Hourglass snapshot before adding second altar
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_SAVE, nil, 0)
        run.unpaidAltars["5002"] = { slotKey = "p1", relicKey = "magdalene", itemId = 734 }
        T.FireCallback(ModCallbacks.MC_POST_GLOWING_HOURGLASS_LOAD, nil, 0)
        assert(SaveManager.GetRunState().unpaidAltars["5001"] ~= nil)
        assert(SaveManager.GetRunState().unpaidAltars["5002"] == nil, "Hourglass rewind must roll back unpaidAltars")

        -- Save & Continue round-trip (plus malformed entry sanitization check)
        SaveManager.GetRunState().unpaidAltars["bad"] = { slotKey = "", relicKey = "isaac", itemId = -1 }
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local SaveManager2 = loadFresh("scripts.core.save_manager")
        SaveManager2.Init(RegisterMod(mod.Name, 1))
        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)

        local restored = SaveManager2.GetRunState()
        assert(restored.unpaidAltars["5001"] ~= nil and restored.unpaidAltars["5001"].slotKey == "p0")
        assert(restored.unpaidAltars["bad"] == nil, "Malformed unpaidAltars entry must be sanitized away")
        assert(restored.naturalPedestals["6001"] ~= nil and restored.naturalPedestals["6001"].itemId == 733)

        -- R Key clears unpaidAltars and naturalPedestals
        p1:UseActiveItem(CollectibleType.COLLECTIBLE_R_KEY)
        assert(next(SaveManager2.GetRunState().unpaidAltars) == nil, "R Key must reset unpaidAltars")
        assert(next(SaveManager2.GetRunState().naturalPedestals) == nil, "R Key must reset naturalPedestals")
    end,
}
