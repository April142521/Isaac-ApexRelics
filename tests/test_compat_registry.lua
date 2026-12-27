local T = require("tests.mock_isaac")

local EXPECTED_RELICS = {
    { index = 1, key = "isaac", nameEN = "Genesis Die", nameCN = "创世之骰", isTainted = false, costArchetype = "standard", phase = 1, pools = { "POOL_SECRET", "POOL_TREASURE" } },
    { index = 2, key = "magdalene", nameEN = "Chalice of Overflow", nameCN = "圣血溢杯", isTainted = false, costArchetype = "standard", phase = 1, pools = { "POOL_ANGEL", "POOL_TREASURE" } },
    { index = 3, key = "cain", nameEN = "Loaded Signet", nameCN = "千王指环", isTainted = false, costArchetype = "wealth", phase = 2, pools = { "POOL_SHOP", "POOL_SECRET" } },
    { index = 4, key = "judas", nameEN = "Thirty Pieces", nameCN = "三十银币", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_DEVIL", "POOL_SHOP" } },
    { index = 5, key = "bluebaby", nameEN = "Crown of Asphyxia", nameCN = "窒息王冠", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_ANGEL", "POOL_SECRET" } },
    { index = 6, key = "eve", nameEN = "Core of the Forbidden", nameCN = "禁果之核", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_DEVIL", "POOL_CURSE" } },
    { index = 7, key = "samson", nameEN = "Pillars of Gaza", nameCN = "锁链断柱", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_TREASURE", "POOL_CURSE" } },
    { index = 8, key = "azazel", nameEN = "Wings of Gehenna", nameCN = "炼狱折翼", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_DEVIL", "POOL_SECRET" } },
    { index = 9, key = "lazarus", nameEN = "Shroud of Rebirth", nameCN = "裹尸布契约", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_ANGEL", "POOL_SECRET" } },
    { index = 10, key = "eden", nameEN = "Prime Seed", nameCN = "原初代码", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_SECRET", "POOL_PLANETARIUM" } },
    { index = 11, key = "lost", nameEN = "Lantern of the Beyond", nameCN = "往生灯笼", isTainted = false, costArchetype = "fragile", phase = 1, pools = { "POOL_ANGEL", "POOL_DEVIL" } },
    { index = 12, key = "lilith", nameEN = "Primeval Womb", nameCN = "万魔母胎", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_DEVIL", "POOL_TREASURE" } },
    { index = 13, key = "keeper", nameEN = "Midas Vault", nameCN = "贪婪金库", isTainted = false, costArchetype = "wealth", phase = 2, pools = { "POOL_SHOP", "POOL_SECRET" } },
    { index = 14, key = "apollyon", nameEN = "Singularity Core", nameCN = "奇点核心", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_PLANETARIUM", "POOL_SECRET" } },
    { index = 15, key = "forgotten", nameEN = "Marrow Resonance", nameCN = "魂骨共鸣", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_CURSE", "POOL_SECRET" } },
    { index = 16, key = "bethany", nameEN = "Codex of Seraphim", nameCN = "圣咏典籍", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_ANGEL", "POOL_LIBRARY" } },
    { index = 17, key = "jacob_esau", nameEN = "Twinbound Knot", nameCN = "双子同心结", isTainted = false, costArchetype = "standard", phase = 2, pools = { "POOL_ANGEL", "POOL_TREASURE" } },
    { index = 18, key = "t_isaac", nameEN = "Echoing Chest", nameCN = "回响之匣", isTainted = true, costArchetype = "standard", phase = 1, pools = { "POOL_SECRET", "POOL_TREASURE" } },
    { index = 19, key = "t_magdalene", nameEN = "Ardour's Embrace", nameCN = "炽爱抱拥", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_ANGEL", "POOL_DEVIL" } },
    { index = 20, key = "t_cain", nameEN = "Philosopher's Crucible", nameCN = "贤者炼金炉", isTainted = true, costArchetype = "standard", phase = 1, pools = { "POOL_SECRET", "POOL_SHOP" } },
    { index = 21, key = "t_judas", nameEN = "Nightfall Verdict", nameCN = "夜幕裁决", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_CURSE" } },
    { index = 22, key = "t_bluebaby", nameEN = "Elemental Cesspool", nameCN = "元素化粪池", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_SECRET", "POOL_CURSE" } },
    { index = 23, key = "t_eve", nameEN = "Crimson Brood", nameCN = "猩红母巢", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_CURSE" } },
    { index = 24, key = "t_samson", nameEN = "Berserker's Jawbone", nameCN = "狂战士之骸", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_CURSE", "POOL_TREASURE" } },
    { index = 25, key = "t_azazel", nameEN = "Covenant of Hemoptysis", nameCN = "瘟疫血契", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_SECRET" } },
    { index = 26, key = "t_lazarus", nameEN = "Hourglass of Duality", nameCN = "命运沙漏", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_ANGEL", "POOL_DEVIL", "POOL_PLANETARIUM" } },
    { index = 27, key = "t_eden", nameEN = "Glitch Kernel", nameCN = "故障核心", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_SECRET", "POOL_ULTRA_SECRET" } },
    { index = 28, key = "t_lost", nameEN = "Shattered Sanctity", nameCN = "破碎圣光", isTainted = true, costArchetype = "fragile", phase = 1, pools = { "POOL_ANGEL", "POOL_DEVIL", "POOL_SECRET" } },
    { index = 29, key = "t_lilith", nameEN = "Umbilical Scourge", nameCN = "脐带鞭挞", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_TREASURE" } },
    { index = 30, key = "t_keeper", nameEN = "Sovereign Black Card", nameCN = "血汗黑卡", isTainted = true, costArchetype = "wealth", phase = 3, pools = { "POOL_SHOP", "POOL_SECRET" } },
    { index = 31, key = "t_apollyon", nameEN = "Plague of the Abyss", nameCN = "末日蝗灾", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_PLANETARIUM" } },
    { index = 32, key = "t_forgotten", nameEN = "Meteoric Ossuary", nameCN = "流星骨陨", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_CURSE", "POOL_TREASURE" } },
    { index = 33, key = "t_bethany", nameEN = "Seal of Solomon", nameCN = "所罗门封印", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_ANGEL", "POOL_SECRET", "POOL_LIBRARY" } },
    { index = 34, key = "t_jacob", nameEN = "Chains of Reckoning", nameCN = "断罪铁索", isTainted = true, costArchetype = "standard", phase = 3, pools = { "POOL_DEVIL", "POOL_CURSE", "POOL_SECRET" } },
}

local function loadFresh(moduleName)
    package.loaded[moduleName] = nil
    return require(moduleName)
end

local function hasValue(list, target)
    for _, v in ipairs(list) do
        if v == target then
            return true
        end
    end
    return false
end

return {
    ["Compat detects profile, REPENTOGON state, callbacks, item quality, and Giantbook"] = function()
        local Compat = loadFresh("scripts.core.compat")
        local activeProfile = _G.__APEX_TEST_PROFILE or "1.0.12e"
        T.Reset(activeProfile)

        assert(Compat.IsRepentogonLoaded() == true)
        assert(Compat.GetProfile() == activeProfile)
        assert(Compat.HasCallback("MC_POST_GLOWING_HOURGLASS_LOAD") == true)
        assert(Compat.HasCallback("MC_DOES_NOT_EXIST") == false)
        assert(Compat.HasCallback(nil) == false)

        if activeProfile == "repentance_plus" then
            assert(Compat.HasCallback("MC_TRY_ADD_TO_BAG_OF_CRAFTING") == true)
        else
            assert(Compat.HasCallback("MC_TRY_ADD_TO_BAG_OF_CRAFTING") == false)
        end

        T.SetRepentogonEnabled(false)
        assert(Compat.IsRepentogonLoaded() == false)
        T.SetRepentogonEnabled(true)
        assert(Compat.IsRepentogonLoaded() == true)

        -- Also explicitly test both profiles inside the same spec run
        T.Reset("1.0.12e")
        assert(Compat.GetProfile() == "1.0.12e")
        T.Reset("repentance_plus")
        assert(Compat.GetProfile() == "repentance_plus")
        T.Reset(activeProfile)

        -- Item quality lookup
        local genesisId = Isaac.GetItemIdByName("Genesis Die")
        assert(Compat.GetItemQuality(genesisId) == 4)
        assert(Compat.GetItemQuality(-1) == 0)
        assert(Compat.GetItemQuality(nil) == 0)

        -- Giantbook wrapper
        local player = T.CreatePlayer(PlayerType.PLAYER_ISAAC)
        assert(Compat.ShowGiantbook("ApexRelicAwaken", 5, player) == true)
        assert(#ItemOverlay._shown == 1)
        assert(ItemOverlay._shown[1].id == Isaac.GetGiantBookIdByName("ApexRelicAwaken"))
        assert(ItemOverlay._shown[1].delay == 5)
        assert(ItemOverlay._shown[1].player == player)

        assert(Compat.ShowGiantbook("NonExistentGiantbook") == false)
        assert(Compat.ShowGiantbook("") == false)
        assert(#ItemOverlay._shown == 1)

        local savedOverlay = _G.ItemOverlay
        _G.ItemOverlay = nil
        assert(Compat.ShowGiantbook("ApexRelicAwaken") == false)
        _G.ItemOverlay = savedOverlay
    end,

    ["Compat JSON fallback round-trips complex values and rejects malformed input safely"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local savedJson = package.loaded.json
        package.loaded.json = nil

        local Compat = loadFresh("scripts.core.compat")
        local payload = {
            version = 1,
            active = true,
            disabled = false,
            ratio = 0.25,
            negative = -42,
            zero = 0,
            text = "Quote: \"hi\" \\ slash\nline\t中文\\u{test}",
            list = { 1, 2, 3, "four", false },
            emptyObj = {},
            nested = {
                isaac = {
                    awarded = true,
                    rerollCount = 4,
                    tags = { "quest", "q5" },
                },
            },
        }

        local encoded = Compat.EncodeJSON(payload)
        assert(type(encoded) == "string" and #encoded > 0)

        local decoded = Compat.DecodeJSON(encoded)
        assert(type(decoded) == "table")
        assert(decoded.version == 1)
        assert(decoded.active == true)
        assert(decoded.disabled == false)
        assert(math.abs(decoded.ratio - 0.25) < 1e-9)
        assert(decoded.negative == -42)
        assert(decoded.zero == 0)
        assert(decoded.text == payload.text)
        assert(#decoded.list == 5 and decoded.list[1] == 1 and decoded.list[4] == "four" and decoded.list[5] == false)
        assert(type(decoded.emptyObj) == "table" and next(decoded.emptyObj) == nil)
        assert(decoded.nested.isaac.awarded == true)
        assert(decoded.nested.isaac.rerollCount == 4)
        assert(decoded.nested.isaac.tags[1] == "quest" and decoded.nested.isaac.tags[2] == "q5")

        -- Unicode escape decoding (pure arithmetic, no >=31-bit shifts)
        local uni = Compat.DecodeJSON('{"ascii":"\\u0041","cn":"\\u521b","pair":"\\uD83D\\uDE00"}')
        assert(type(uni) == "table")
        assert(uni.ascii == "A")
        assert(uni.cn == "创")
        assert(#uni.pair == 4)

        -- Malformed / empty / non-string inputs must safely return nil without throwing
        local badInputs = {
            "",
            "   \n\t ",
            "{bad json",
            '{"a":1,}',
            "[1, 2,]",
            '{"a":1} trailing',
            '{"a":01}',
            '{"a":"unterminated}',
            '{"a":"bad\\xescape"}',
            "[1, 2",
            "tru",
            "fals",
            "nul",
            nil,
            123,
            {},
        }
        for _, bad in ipairs(badInputs) do
            local ok, res = pcall(Compat.DecodeJSON, bad)
            assert(ok, "DecodeJSON threw on input: " .. tostring(bad))
            assert(res == nil, "DecodeJSON expected nil on input: " .. tostring(bad) .. ", got: " .. tostring(res))
        end

        -- Delegates to built-in REPENTOGON json module when available
        local encodeCalls, decodeCalls = 0, 0
        package.loaded.json = {
            encode = function(v)
                encodeCalls = encodeCalls + 1
                return '{"delegated":' .. tostring(v.ok) .. '}'
            end,
            decode = function(s)
                decodeCalls = decodeCalls + 1
                if s == "BOOM" then
                    error("bad native json")
                end
                return { delegated = true }
            end,
        }
        local enc2 = Compat.EncodeJSON({ ok = true })
        assert(encodeCalls == 1 and enc2 == '{"delegated":true}')
        local dec2 = Compat.DecodeJSON('{"delegated":true}')
        assert(decodeCalls == 1 and dec2 and dec2.delegated == true)
        assert(Compat.DecodeJSON("BOOM") == nil)

        package.loaded.json = savedJson
    end,

    ["Registry resolves 34 distinct items matching items.xml and Spec §5"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Registry = loadFresh("scripts.core.registry")
        Registry.ResolveItemIds()

        local all = Registry.GetAll()
        assert(#all == 34, "Expected 34 registry entries, got " .. tostring(#all))

        local seenKeys = {}
        local seenIds = {}
        local phase1Keys = {}
        local wealthKeys = {}
        local fragileKeys = {}
        local standardCount = 0

        for i, expected in ipairs(EXPECTED_RELICS) do
            local def = all[i]
            assert(def ~= nil, "Missing entry at index " .. tostring(i))
            assert(def.index == expected.index)
            assert(def.key == expected.key, "Key mismatch at #" .. tostring(i) .. ": " .. tostring(def.key))
            assert(def.nameEN == expected.nameEN, "nameEN mismatch for " .. expected.key)
            assert(def.nameCN == expected.nameCN, "nameCN mismatch for " .. expected.key)
            assert(type(def.subtitleEN) == "string" and #def.subtitleEN > 0, "Missing subtitleEN for " .. expected.key)
            assert(type(def.subtitleCN) == "string" and #def.subtitleCN > 0, "Missing subtitleCN for " .. expected.key)
            assert(def.isTainted == expected.isTainted, "isTainted mismatch for " .. expected.key)
            assert(def.costArchetype == expected.costArchetype, "costArchetype mismatch for " .. expected.key)
            assert(def.phase == expected.phase, "phase mismatch for " .. expected.key)
            assert(type(def.playerTypes) == "table" and #def.playerTypes >= 1)
            assert(type(def.pools) == "table" and #def.pools == #expected.pools, "Pool count mismatch for " .. expected.key)
            for _, poolName in ipairs(expected.pools) do
                assert(hasValue(def.pools, ItemPoolType[poolName]), "Missing pool " .. poolName .. " for " .. expected.key)
            end

            assert(not seenKeys[def.key], "Duplicate key: " .. def.key)
            seenKeys[def.key] = true

            local expectedId = Isaac.GetItemIdByName(expected.nameEN)
            assert(type(def.itemId) == "number" and def.itemId > 0, "Unresolved itemId for " .. expected.key)
            assert(def.itemId == expectedId, "itemId mismatch for " .. expected.key)
            assert(not seenIds[def.itemId], "Duplicate itemId: " .. tostring(def.itemId))
            seenIds[def.itemId] = true

            assert(Registry.GetByKey(def.key) == def)
            assert(Registry.GetByItemId(def.itemId) == def)
            assert(Registry.IsApexRelic(def.itemId) == true)

            if def.phase == 1 then
                phase1Keys[def.key] = true
            end
            if def.costArchetype == "wealth" then
                wealthKeys[def.key] = true
            elseif def.costArchetype == "fragile" then
                fragileKeys[def.key] = true
            elseif def.costArchetype == "standard" then
                standardCount = standardCount + 1
            else
                error("Unexpected costArchetype: " .. tostring(def.costArchetype))
            end
        end

        assert(Registry.GetByItemId(CollectibleType.COLLECTIBLE_SAD_ONION) == nil)
        assert(Registry.IsApexRelic(CollectibleType.COLLECTIBLE_SAD_ONION) == false)
        assert(Registry.IsApexRelic(-1) == false)
        assert(Registry.IsApexRelic(nil) == false)

        -- Exact phase 1 set (6 entries)
        local p1Count = 0
        for _ in pairs(phase1Keys) do p1Count = p1Count + 1 end
        assert(p1Count == 6, "Expected 6 phase=1 relics, got " .. tostring(p1Count))
        for _, k in ipairs({ "isaac", "magdalene", "lost", "t_isaac", "t_cain", "t_lost" }) do
            assert(phase1Keys[k], "Missing phase=1 relic: " .. k)
        end

        -- Exact cost archetypes per Spec §4.4
        local wealthCount, fragileCount = 0, 0
        for _ in pairs(wealthKeys) do wealthCount = wealthCount + 1 end
        for _ in pairs(fragileKeys) do fragileCount = fragileCount + 1 end
        assert(wealthCount == 3 and wealthKeys.cain and wealthKeys.keeper and wealthKeys.t_keeper)
        assert(fragileCount == 2 and fragileKeys.lost and fragileKeys.t_lost)
        assert(standardCount == 29)
    end,

    ["Registry collapses all 6 sub-form pairs and resolves players cleanly"] = function()
        T.Reset(_G.__APEX_TEST_PROFILE or "1.0.12e")
        local Registry = loadFresh("scripts.core.registry")
        Registry.ResolveItemIds()

        local pairsToCheck = {
            { "PLAYER_LAZARUS", "PLAYER_LAZARUS2", "lazarus" },
            { "PLAYER_JUDAS", "PLAYER_BLACKJUDAS", "judas" },
            { "PLAYER_THEFORGOTTEN", "PLAYER_THESOUL", "forgotten" },
            { "PLAYER_JACOB", "PLAYER_ESAU", "jacob_esau" },
            { "PLAYER_LAZARUS_B", "PLAYER_LAZARUS2_B", "t_lazarus" },
            { "PLAYER_THEFORGOTTEN_B", "PLAYER_THESOUL_B", "t_forgotten" },
        }

        for _, pair in ipairs(pairsToCheck) do
            local keyA = Registry.GetLogicalKey(PlayerType[pair[1]])
            local keyB = Registry.GetLogicalKey(PlayerType[pair[2]])
            assert(keyA == pair[3], pair[1] .. " resolved to " .. tostring(keyA))
            assert(keyB == pair[3], pair[2] .. " resolved to " .. tostring(keyB))
            assert(keyA == keyB)

            local pA = T.CreatePlayer(PlayerType[pair[1]])
            local pB = T.CreatePlayer(PlayerType[pair[2]])
            assert(Registry.GetByPlayer(pA) == Registry.GetByPlayer(pB))
            assert(Registry.GetByPlayer(pA).key == pair[3])
        end

        assert(Registry.GetLogicalKey(PlayerType.PLAYER_JACOB2_B) == "t_jacob")
        assert(Registry.GetLogicalKey(PlayerType.PLAYER_POSSESSOR) == nil)
        assert(Registry.GetLogicalKey(9999) == nil)
        assert(Registry.GetByPlayer(nil) == nil)
        assert(Registry.GetByKey("nonexistent") == nil)
    end,
}
