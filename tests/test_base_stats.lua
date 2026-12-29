local T = require("tests.mock_isaac")

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function approxEqual(a, b, eps)
    return math.abs((a or 0) - (b or 0)) <= (eps or 1e-4)
end

local function setupBase()
    _G.EID = nil
    T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
    local mod = RegisterMod("BaseStatsTest", 1)
    local Registry = loadFresh("scripts.core.registry")
    Registry.ResolveItemIds()
    local SaveManager = loadFresh("scripts.core.save_manager")
    SaveManager.Init(mod)
    local Utils = loadFresh("scripts.core.utils")
    local BaseStats = loadFresh("scripts.core.base_stats")
    BaseStats.Init(mod, {
        Registry = Registry,
        SaveManager = SaveManager,
        Utils = Utils,
    })
    T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, false)
    return mod, Registry, SaveManager, Utils, BaseStats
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

return {
    test_registry_all_34_have_base_stats_and_zero_hp_for_restricted_characters = function()
        local _, Registry = setupBase()
        local all = Registry.GetAll()
        assert(#all == 34, "Expected 34 registry entries")

        local noHpKeys = {
            lost = true,
            t_lost = true,
            keeper = true,
            t_keeper = true,
            eve = true,
        }

        for _, def in ipairs(all) do
            assert(type(def.baseStats) == "table", "Missing baseStats on " .. def.key)
            local statCount = 0
            for _ in pairs(def.baseStats) do
                statCount = statCount + 1
            end
            assert(statCount >= 2 and statCount <= 3,
                "Expected 2-3 base stats for " .. def.key .. ", got " .. tostring(statCount))

            if noHpKeys[def.key] then
                assert(def.baseStats.maxHearts == nil, def.key .. " must NOT grant maxHearts")
                assert(def.baseStats.soulHearts == nil, def.key .. " must NOT grant soulHearts")
                assert(def.baseStats.blackHearts == nil, def.key .. " must NOT grant blackHearts")
                assert(def.baseStats.boneHearts == nil, def.key .. " must NOT grant boneHearts")
            end
        end

        -- Spot check Spec §4.7 exact values
        assert(approxEqual(Registry.GetByKey("magdalene").baseStats.speed, 0.25))
        assert(Registry.GetByKey("magdalene").baseStats.maxHearts == 2)
        assert(Registry.GetByKey("cain").baseStats.luck == 2 and approxEqual(Registry.GetByKey("cain").baseStats.range, 1.5))
        assert(Registry.GetByKey("judas").baseStats.blackHearts == 2)
        assert(Registry.GetByKey("bluebaby").baseStats.soulHearts == 4)
        assert(Registry.GetByKey("forgotten").baseStats.boneHearts == 1)
        assert(approxEqual(Registry.GetByKey("eden").baseStats.damage, 0.8)
            and approxEqual(Registry.GetByKey("eden").baseStats.tears, 0.4)
            and approxEqual(Registry.GetByKey("eden").baseStats.speed, 0.15))
    end,

    test_evaluate_cache_applies_all_stat_types_across_all_34_relics = function()
        local _, Registry, _, Utils = setupBase()

        for _, def in ipairs(Registry.GetAll()) do
            local pType = def.playerTypes[1] or PlayerType.PLAYER_ISAAC
            local player = T.CreatePlayer(pType, {
                damage = 3.5,
                maxFireDelay = 10.0,
                moveSpeed = 1.0,
                tearRange = 260.0,
                luck = 0.0,
            })
            player:AddCollectible(def.itemId, 0, true)
            player:AddCacheFlags(CacheFlag.CACHE_ALL)
            player:EvaluateItems()

            local bs = def.baseStats
            if bs.damage then
                assert(approxEqual(player.Damage, 3.5 + bs.damage),
                    def.key .. ": damage mismatch, got " .. tostring(player.Damage))
            else
                assert(approxEqual(player.Damage, 3.5), def.key .. ": unexpected damage change")
            end

            if bs.tears then
                local refPlayer = { MaxFireDelay = 10.0 }
                Utils.AddFlatTears(refPlayer, bs.tears)
                assert(approxEqual(player.MaxFireDelay, refPlayer.MaxFireDelay),
                    def.key .. ": tears MaxFireDelay mismatch, got " .. tostring(player.MaxFireDelay))
            else
                assert(approxEqual(player.MaxFireDelay, 10.0), def.key .. ": unexpected tears change")
            end

            if bs.speed then
                assert(approxEqual(player.MoveSpeed, math.min(2.0, 1.0 + bs.speed)),
                    def.key .. ": speed mismatch, got " .. tostring(player.MoveSpeed))
            else
                assert(approxEqual(player.MoveSpeed, 1.0), def.key .. ": unexpected speed change")
            end

            if bs.range then
                assert(approxEqual(player.TearRange, 260.0 + bs.range * 40.0),
                    def.key .. ": range mismatch, got " .. tostring(player.TearRange))
            else
                assert(approxEqual(player.TearRange, 260.0), def.key .. ": unexpected range change")
            end

            if bs.luck then
                assert(approxEqual(player.Luck, bs.luck),
                    def.key .. ": luck mismatch, got " .. tostring(player.Luck))
            else
                assert(approxEqual(player.Luck, 0.0), def.key .. ": unexpected luck change")
            end
        end
    end,

    test_one_time_heart_grants_apply_once_and_never_duplicate_on_continue = function()
        local mod, Registry, SaveManager = setupBase()

        -- Red heart container + fill (Magdalene)
        local mag = T.CreatePlayer(PlayerType.PLAYER_MAGDALENE, { controllerIndex = 0, hearts = 6, maxHearts = 6 })
        local magDef = Registry.GetByKey("magdalene")
        mag:AddCollectible(magDef.itemId, 0, true)
        assert(mag:GetMaxHearts() == 8 and mag:GetHearts() == 8, "Expected +1 red container filled")
        assert(SaveManager.GetRelicData(mag, "magdalene").baseHeartsGranted == true)

        -- Soul hearts (Blue Baby)
        local bb = T.CreatePlayer(PlayerType.PLAYER_BLUEBABY, { controllerIndex = 1, hearts = 0, maxHearts = 0, soulHearts = 6 })
        local bbDef = Registry.GetByKey("bluebaby")
        bb:AddCollectible(bbDef.itemId, 0, true)
        assert(bb:GetSoulHearts() == 10, "Expected +2 soul hearts (+4 half-hearts)")

        -- Black hearts (Judas)
        local judas = T.CreatePlayer(PlayerType.PLAYER_JUDAS, { controllerIndex = 2, hearts = 2, maxHearts = 2, soulHearts = 0 })
        local judasDef = Registry.GetByKey("judas")
        judas:AddCollectible(judasDef.itemId, 0, true)
        assert(judas:GetSoulHearts() == 2 and judas:GetBlackHearts() > 0, "Expected +1 black heart")

        -- Bone hearts (Forgotten)
        local forg = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN, { controllerIndex = 3, hearts = 4, maxHearts = 0, boneHearts = 2 })
        local forgDef = Registry.GetByKey("forgotten")
        forg:AddCollectible(forgDef.itemId, 0, true)
        assert(forg:GetBoneHearts() == 3, "Expected +1 bone heart")

        -- Save & Continue must NOT duplicate hearts even if MC_POST_ADD_COLLECTIBLE fires again
        T.FireCallback(ModCallbacks.MC_PRE_GAME_EXIT, nil, true)
        local saved = Isaac.LoadModData(mod)
        assert(type(saved) == "string" and #saved > 0)

        T.FireCallback(ModCallbacks.MC_POST_GAME_STARTED, nil, true)
        mag:AddCollectible(magDef.itemId, 0, true)
        bb:AddCollectible(bbDef.itemId, 0, false)
        judas:AddCollectible(judasDef.itemId, 0, true)
        forg:AddCollectible(forgDef.itemId, 0, true)

        assert(mag:GetMaxHearts() == 8 and mag:GetHearts() == 8, "Magdalene hearts must not duplicate on continue")
        assert(bb:GetSoulHearts() == 10, "Blue Baby soul hearts must not duplicate on continue")
        assert(judas:GetSoulHearts() == 2, "Judas black hearts must not duplicate on continue")
        assert(forg:GetBoneHearts() == 3, "Forgotten bone hearts must not duplicate on continue")
    end,

    test_format_summary_and_eid_prepends_green_stat_line = function()
        local mod, Registry, _, _, BaseStats = setupBase()
        local magStats = Registry.GetByKey("magdalene").baseStats
        assert(BaseStats.FormatSummary(magStats, "cn") == "↑ +0.25 移速，+1 红心容器",
            "Unexpected CN summary: " .. tostring(BaseStats.FormatSummary(magStats, "cn")))
        assert(BaseStats.FormatSummary(magStats, "en") == "↑ +0.25 Speed, +1 Red Heart Container",
            "Unexpected EN summary: " .. tostring(BaseStats.FormatSummary(magStats, "en")))
        assert(BaseStats.FormatSummary(nil, "en") == "")
        assert(BaseStats.FormatSummary({}, "cn") == "")

        local eid = installMockEID()
        local EIDIntegration = loadFresh("scripts.core.eid_integration")
        EIDIntegration.Init(mod)

        local magDef = Registry.GetByKey("magdalene")
        local enDesc = eid._collectibles["en_us"][magDef.itemId].desc
        local cnDesc = eid._collectibles["zh_cn"][magDef.itemId].desc
        assert(enDesc:find("↑ +0.25 Speed, +1 Red Heart Container", 1, true) ~= nil,
            "Expected EN EID to include formatted base stat line, got: " .. tostring(enDesc))
        assert(cnDesc:find("↑ +0.25 移速，+1 红心容器", 1, true) ~= nil,
            "Expected CN EID to include formatted base stat line, got: " .. tostring(cnDesc))
        assert(enDesc:find("{{ColorLime}}", 1, true) ~= nil, "Expected green color markup in EN EID")
        assert(cnDesc:find("{{ColorLime}}", 1, true) ~= nil, "Expected green color markup in CN EID")
    end,

    test_tainted_soul_receives_speed_base_stat_from_tainted_forgotten_twin = function()
        local _, Registry = setupBase()
        local body = T.CreatePlayer(PlayerType.PLAYER_THEFORGOTTEN_B, { controllerIndex = 0, moveSpeed = 1.0 })
        local soul = T.CreatePlayer(PlayerType.PLAYER_THESOUL_B, { controllerIndex = 0, moveSpeed = 1.0 })
        body:SetOtherTwin(soul)
        soul:SetOtherTwin(body)
        soul:SetMainTwin(body)
        body:SetMainTwin(body)

        local def = Registry.GetByKey("t_forgotten")
        body:AddCollectible(def.itemId, 0, true)

        soul.MoveSpeed = 1.0
        soul:AddCacheFlags(CacheFlag.CACHE_SPEED)
        soul:EvaluateItems()
        assert(approxEqual(soul.MoveSpeed, 1.20),
            "T. Soul (who does all movement) must receive +0.20 MoveSpeed from T. Forgotten's Meteoric Ossuary, got " .. tostring(soul.MoveSpeed))
    end,
}
