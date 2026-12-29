-- 34-character exclusive relic registry, sub-form mapping, pools, and altar archetypes.

local Registry = {}

local RAW_DEFS = {
    -- Normal Characters (1-17)
    {
        index = 1,
        key = "isaac",
        nameEN = "Genesis Die",
        nameCN = "创世之骰",
        subtitleEN = "Rerolls carve eternity",
        subtitleCN = "重随镌刻永恒",
        isTainted = false,
        playerTypeNames = { "PLAYER_ISAAC" },
        poolNames = { "POOL_SECRET", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 1,
        baseStats = { tears = 0.5, luck = 1 },
    },
    {
        index = 2,
        key = "magdalene",
        nameEN = "Chalice of Overflow",
        nameCN = "圣血溢杯",
        subtitleEN = "Mercy spills into wrath",
        subtitleCN = "慈悲满溢化怒涛",
        isTainted = false,
        playerTypeNames = { "PLAYER_MAGDALENE" },
        poolNames = { "POOL_ANGEL", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 1,
        baseStats = { speed = 0.25, maxHearts = 2 },
    },
    {
        index = 3,
        key = "cain",
        nameEN = "Loaded Signet",
        nameCN = "千王指环",
        subtitleEN = "Fate obeys the house",
        subtitleCN = "宿命俯首庄家",
        isTainted = false,
        playerTypeNames = { "PLAYER_CAIN" },
        poolNames = { "POOL_SHOP", "POOL_SECRET" },
        costArchetype = "wealth",
        phase = 2,
        baseStats = { luck = 2, range = 1.5 },
    },
    {
        index = 4,
        key = "judas",
        nameEN = "Thirty Pieces",
        nameCN = "三十银币",
        subtitleEN = "Silver buys betrayal",
        subtitleCN = "银光铸就背叛",
        isTainted = false,
        playerTypeNames = { "PLAYER_JUDAS", "PLAYER_BLACKJUDAS" },
        poolNames = { "POOL_DEVIL", "POOL_SHOP" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { tears = 0.5, speed = 0.15, blackHearts = 2 },
    },
    {
        index = 5,
        key = "bluebaby",
        nameEN = "Crown of Asphyxia",
        nameCN = "窒息王冠",
        subtitleEN = "Breath turned to spirit",
        subtitleCN = "息绝凝作灵光",
        isTainted = false,
        playerTypeNames = { "PLAYER_BLUEBABY" },
        poolNames = { "POOL_ANGEL", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { soulHearts = 4, tears = 0.5 },
    },
    {
        index = 6,
        key = "eve",
        nameEN = "Core of the Forbidden",
        nameCN = "禁果之核",
        subtitleEN = "Blood summons the murder",
        subtitleCN = "鲜血召来鸦群",
        isTainted = false,
        playerTypeNames = { "PLAYER_EVE" },
        poolNames = { "POOL_DEVIL", "POOL_CURSE" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { damage = 1.0, tears = 0.5, speed = 0.15 },
    },
    {
        index = 7,
        key = "samson",
        nameEN = "Pillars of Gaza",
        nameCN = "锁链断柱",
        subtitleEN = "Ruin answers every wound",
        subtitleCN = "每次伤痛皆唤崩塌",
        isTainted = false,
        playerTypeNames = { "PLAYER_SAMSON" },
        poolNames = { "POOL_TREASURE", "POOL_CURSE" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { tears = 0.5, maxHearts = 2 },
    },
    {
        index = 8,
        key = "azazel",
        nameEN = "Wings of Gehenna",
        nameCN = "炼狱折翼",
        subtitleEN = "Ashes ignite on release",
        subtitleCN = "收束之时余烬爆燃",
        isTainted = false,
        playerTypeNames = { "PLAYER_AZAZEL" },
        poolNames = { "POOL_DEVIL", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { range = 2.0, tears = 0.5 },
    },
    {
        index = 9,
        key = "lazarus",
        nameEN = "Shroud of Rebirth",
        nameCN = "裹尸布契约",
        subtitleEN = "Death pays its tithe",
        subtitleCN = "死亡亦需纳贡",
        isTainted = false,
        playerTypeNames = { "PLAYER_LAZARUS", "PLAYER_LAZARUS2" },
        poolNames = { "POOL_ANGEL", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { damage = 0.8, tears = 0.5, speed = 0.15 },
    },
    {
        index = 10,
        key = "eden",
        nameEN = "Prime Seed",
        nameCN = "原初代码",
        subtitleEN = "Compile the beginning",
        subtitleCN = "编译万物伊始",
        isTainted = false,
        playerTypeNames = { "PLAYER_EDEN" },
        poolNames = { "POOL_SECRET", "POOL_PLANETARIUM" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { damage = 0.8, tears = 0.4, speed = 0.15 },
    },
    {
        index = 11,
        key = "lost",
        nameEN = "Lantern of the Beyond",
        nameCN = "往生灯笼",
        subtitleEN = "Pass through the veil",
        subtitleCN = "提灯穿行彼岸",
        isTainted = false,
        playerTypeNames = { "PLAYER_THELOST" },
        poolNames = { "POOL_ANGEL", "POOL_DEVIL" },
        costArchetype = "fragile",
        phase = 1,
        baseStats = { speed = 0.20, tears = 0.6, luck = 1 },
    },
    {
        index = 12,
        key = "lilith",
        nameEN = "Primeval Womb",
        nameCN = "万魔母胎",
        subtitleEN = "The brood echoes on",
        subtitleCN = "群魔回响不绝",
        isTainted = false,
        playerTypeNames = { "PLAYER_LILITH" },
        poolNames = { "POOL_DEVIL", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { tears = 0.6, speed = 0.15 },
    },
    {
        index = 13,
        key = "keeper",
        nameEN = "Midas Vault",
        nameCN = "贪婪金库",
        subtitleEN = "Coin is cartridge",
        subtitleCN = "金铸弹壳，财即火力",
        isTainted = false,
        playerTypeNames = { "PLAYER_KEEPER" },
        poolNames = { "POOL_SHOP", "POOL_SECRET" },
        costArchetype = "wealth",
        phase = 2,
        baseStats = { tears = 0.6, speed = 0.15 },
    },
    {
        index = 14,
        key = "apollyon",
        nameEN = "Singularity Core",
        nameCN = "奇点核心",
        subtitleEN = "All matter bends inward",
        subtitleCN = "万象向心坍缩",
        isTainted = false,
        playerTypeNames = { "PLAYER_APOLLYON" },
        poolNames = { "POOL_PLANETARIUM", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { damage = 1.0, tears = 0.5 },
    },
    {
        index = 15,
        key = "forgotten",
        nameEN = "Marrow Resonance",
        nameCN = "魂骨共鸣",
        subtitleEN = "Two halves, one strike",
        subtitleCN = "骨魂双身，同频共振",
        isTainted = false,
        playerTypeNames = { "PLAYER_THEFORGOTTEN", "PLAYER_THESOUL" },
        poolNames = { "POOL_CURSE", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { damage = 1.0, tears = 0.5, boneHearts = 1 },
    },
    {
        index = 16,
        key = "bethany",
        nameEN = "Codex of Seraphim",
        nameCN = "圣咏典籍",
        subtitleEN = "Flames ascend in choir",
        subtitleCN = "圣火合唱升天",
        isTainted = false,
        playerTypeNames = { "PLAYER_BETHANY" },
        poolNames = { "POOL_ANGEL", "POOL_LIBRARY" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { tears = 0.5, speed = 0.15, maxHearts = 2 },
    },
    {
        index = 17,
        key = "jacob_esau",
        nameEN = "Twinbound Knot",
        nameCN = "双子同心结",
        subtitleEN = "Bound by searing light",
        subtitleCN = "炽光系双生",
        isTainted = false,
        playerTypeNames = { "PLAYER_JACOB", "PLAYER_ESAU" },
        poolNames = { "POOL_ANGEL", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 2,
        baseStats = { speed = 0.15, tears = 0.5, damage = 0.8 },
    },

    -- Tainted Characters (18-34)
    {
        index = 18,
        key = "t_isaac",
        nameEN = "Echoing Chest",
        nameCN = "回响之匣",
        subtitleEN = "What you leave endures",
        subtitleCN = "舍弃之物长存回响",
        isTainted = true,
        playerTypeNames = { "PLAYER_ISAAC_B" },
        poolNames = { "POOL_SECRET", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 1,
        baseStats = { damage = 0.8, tears = 0.5, luck = 1 },
    },
    {
        index = 19,
        key = "t_magdalene",
        nameEN = "Ardour's Embrace",
        nameCN = "炽爱抱拥",
        subtitleEN = "Love breaks the stone",
        subtitleCN = "炽爱击碎顽石",
        isTainted = true,
        playerTypeNames = { "PLAYER_MAGDALENE_B" },
        poolNames = { "POOL_ANGEL", "POOL_DEVIL" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { speed = 0.25, maxHearts = 2 },
    },
    {
        index = 20,
        key = "t_cain",
        nameEN = "Philosopher's Crucible",
        nameCN = "贤者炼金炉",
        subtitleEN = "Refine without loss",
        subtitleCN = "百炼精纯，分毫不失",
        isTainted = true,
        playerTypeNames = { "PLAYER_CAIN_B" },
        poolNames = { "POOL_SECRET", "POOL_SHOP" },
        costArchetype = "standard",
        phase = 1,
        baseStats = { speed = 0.15, tears = 0.5, luck = 2 },
    },
    {
        index = 21,
        key = "t_judas",
        nameEN = "Nightfall Verdict",
        nameCN = "夜幕裁决",
        subtitleEN = "Shadows strike twice",
        subtitleCN = "暗影复斩两次",
        isTainted = true,
        playerTypeNames = { "PLAYER_JUDAS_B" },
        poolNames = { "POOL_DEVIL", "POOL_CURSE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 0.8, speed = 0.20, blackHearts = 2 },
    },
    {
        index = 22,
        key = "t_bluebaby",
        nameEN = "Elemental Cesspool",
        nameCN = "元素化粪池",
        subtitleEN = "Filth meets alchemy",
        subtitleCN = "污秽交汇成炼金",
        isTainted = true,
        playerTypeNames = { "PLAYER_BLUEBABY_B" },
        poolNames = { "POOL_SECRET", "POOL_CURSE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { soulHearts = 4, tears = 0.5, speed = 0.15 },
    },
    {
        index = 23,
        key = "t_eve",
        nameEN = "Crimson Brood",
        nameCN = "猩红母巢",
        subtitleEN = "Clots crowned in iron",
        subtitleCN = "血块加冕铁甲",
        isTainted = true,
        playerTypeNames = { "PLAYER_EVE_B" },
        poolNames = { "POOL_DEVIL", "POOL_CURSE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { tears = 0.6, damage = 0.8, maxHearts = 2 },
    },
    {
        index = 24,
        key = "t_samson",
        nameEN = "Berserker's Jawbone",
        nameCN = "狂战士之骸",
        subtitleEN = "Fury cleaves the earth",
        subtitleCN = "狂怒劈裂大地",
        isTainted = true,
        playerTypeNames = { "PLAYER_SAMSON_B" },
        poolNames = { "POOL_CURSE", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { speed = 0.20, tears = 0.5, damage = 0.8 },
    },
    {
        index = 25,
        key = "t_azazel",
        nameEN = "Covenant of Hemoptysis",
        nameCN = "瘟疫血契",
        subtitleEN = "Blight forks in crimson",
        subtitleCN = "血咒分叉蔓延",
        isTainted = true,
        playerTypeNames = { "PLAYER_AZAZEL_B" },
        poolNames = { "POOL_DEVIL", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { range = 2.0, tears = 0.5, speed = 0.15 },
    },
    {
        index = 26,
        key = "t_lazarus",
        nameEN = "Hourglass of Duality",
        nameCN = "命运沙漏",
        subtitleEN = "Two lives turn as one",
        subtitleCN = "双命流转如一",
        isTainted = true,
        playerTypeNames = { "PLAYER_LAZARUS_B", "PLAYER_LAZARUS2_B" },
        poolNames = { "POOL_ANGEL", "POOL_DEVIL", "POOL_PLANETARIUM" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 0.8, tears = 0.5, speed = 0.15 },
    },
    {
        index = 27,
        key = "t_eden",
        nameEN = "Glitch Kernel",
        nameCN = "故障核心",
        subtitleEN = "Entropy ascends",
        subtitleCN = "熵增跃迁升格",
        isTainted = true,
        playerTypeNames = { "PLAYER_EDEN_B" },
        poolNames = { "POOL_SECRET", "POOL_ULTRA_SECRET" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 1.0, tears = 0.5, luck = 1 },
    },
    {
        index = 28,
        key = "t_lost",
        nameEN = "Shattered Sanctity",
        nameCN = "破碎圣光",
        subtitleEN = "Perfection burns bright",
        subtitleCN = "无瑕之光炽烈燃烧",
        isTainted = true,
        playerTypeNames = { "PLAYER_THELOST_B" },
        poolNames = { "POOL_ANGEL", "POOL_DEVIL", "POOL_SECRET" },
        costArchetype = "fragile",
        phase = 1,
        baseStats = { speed = 0.20, tears = 0.6, luck = 1 },
    },
    {
        index = 29,
        key = "t_lilith",
        nameEN = "Umbilical Scourge",
        nameCN = "脐带鞭挞",
        subtitleEN = "Rhythm rends the air",
        subtitleCN = "连鞭节拍撕裂长空",
        isTainted = true,
        playerTypeNames = { "PLAYER_LILITH_B" },
        poolNames = { "POOL_DEVIL", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 1.0, tears = 0.5, speed = 0.15 },
    },
    {
        index = 30,
        key = "t_keeper",
        nameEN = "Sovereign Black Card",
        nameCN = "血汗黑卡",
        subtitleEN = "Every purchase compounds",
        subtitleCN = "每次消费复利暴涨",
        isTainted = true,
        playerTypeNames = { "PLAYER_KEEPER_B" },
        poolNames = { "POOL_SHOP", "POOL_SECRET" },
        costArchetype = "wealth",
        phase = 3,
        baseStats = { tears = 0.6, speed = 0.20 },
    },
    {
        index = 31,
        key = "t_apollyon",
        nameEN = "Plague of the Abyss",
        nameCN = "末日蝗灾",
        subtitleEN = "The swarm mutates",
        subtitleCN = "蝗群灾厄异变",
        isTainted = true,
        playerTypeNames = { "PLAYER_APOLLYON_B" },
        poolNames = { "POOL_DEVIL", "POOL_PLANETARIUM" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 1.0, tears = 0.5, speed = 0.15 },
    },
    {
        index = 32,
        key = "t_forgotten",
        nameEN = "Meteoric Ossuary",
        nameCN = "流星骨陨",
        subtitleEN = "Bones fall like stars",
        subtitleCN = "骸骨坠如星陨",
        isTainted = true,
        playerTypeNames = { "PLAYER_THEFORGOTTEN_B", "PLAYER_THESOUL_B" },
        poolNames = { "POOL_CURSE", "POOL_TREASURE" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { speed = 0.20, damage = 1.0, boneHearts = 1 },
    },
    {
        index = 33,
        key = "t_bethany",
        nameEN = "Seal of Solomon",
        nameCN = "所罗门封印",
        subtitleEN = "Wishes leave embers",
        subtitleCN = "祈愿残烬凝作星火",
        isTainted = true,
        playerTypeNames = { "PLAYER_BETHANY_B" },
        poolNames = { "POOL_ANGEL", "POOL_SECRET", "POOL_LIBRARY" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { damage = 0.8, tears = 0.5, soulHearts = 4 },
    },
    {
        index = 34,
        key = "t_jacob",
        nameEN = "Chains of Reckoning",
        nameCN = "断罪铁索",
        subtitleEN = "Ride the dark revenant",
        subtitleCN = "驾驭暗影亡魂",
        isTainted = true,
        playerTypeNames = { "PLAYER_JACOB_B", "PLAYER_JACOB2_B" },
        poolNames = { "POOL_DEVIL", "POOL_CURSE", "POOL_SECRET" },
        costArchetype = "standard",
        phase = 3,
        baseStats = { speed = 0.25, tears = 0.5, damage = 0.8 },
    },
}

local entries = {}
local byKey = {}
local byPlayerType = {}
local byItemId = {}

for i, raw in ipairs(RAW_DEFS) do
    local def = {
        index = raw.index,
        key = raw.key,
        nameEN = raw.nameEN,
        nameCN = raw.nameCN,
        subtitleEN = raw.subtitleEN,
        subtitleCN = raw.subtitleCN,
        isTainted = raw.isTainted,
        playerTypes = {},
        pools = {},
        costArchetype = raw.costArchetype,
        phase = raw.phase,
        baseStats = raw.baseStats,
        itemId = -1,
    }
    entries[i] = def
    byKey[def.key] = def
end

local function refreshEnums()
    local nextByPlayerType = {}
    for i, raw in ipairs(RAW_DEFS) do
        local def = entries[i]
        local playerTypes = {}
        if PlayerType ~= nil then
            for _, ptName in ipairs(raw.playerTypeNames) do
                local ptVal = PlayerType[ptName]
                if type(ptVal) == "number" then
                    playerTypes[#playerTypes + 1] = ptVal
                    nextByPlayerType[ptVal] = def.key
                end
            end
        end
        local pools = {}
        if ItemPoolType ~= nil then
            for _, poolName in ipairs(raw.poolNames) do
                local poolVal = ItemPoolType[poolName]
                if type(poolVal) == "number" then
                    pools[#pools + 1] = poolVal
                end
            end
        end
        def.playerTypes = playerTypes
        def.pools = pools
    end
    byPlayerType = nextByPlayerType
end

refreshEnums()

function Registry.ResolveItemIds()
    refreshEnums()
    local nextByItemId = {}
    for _, def in ipairs(entries) do
        local id = -1
        if Isaac ~= nil and type(Isaac.GetItemIdByName) == "function" then
            local resolved = Isaac.GetItemIdByName(def.nameEN)
            if type(resolved) == "number" and resolved > 0 then
                id = resolved
            end
        end
        def.itemId = id
        if id > 0 then
            nextByItemId[id] = def
        end
    end
    byItemId = nextByItemId
end

function Registry.GetAll()
    return entries
end

function Registry.GetLogicalKey(playerType)
    if type(playerType) ~= "number" then
        return nil
    end
    return byPlayerType[playerType]
end

function Registry.GetByKey(key)
    if type(key) ~= "string" then
        return nil
    end
    return byKey[key]
end

function Registry.GetByPlayer(player)
    if not player or type(player.GetPlayerType) ~= "function" then
        return nil
    end
    local key = Registry.GetLogicalKey(player:GetPlayerType())
    if not key then
        return nil
    end
    return byKey[key]
end

function Registry.GetByItemId(itemId)
    if type(itemId) ~= "number" or itemId <= 0 then
        return nil
    end
    return byItemId[itemId]
end

function Registry.IsApexRelic(itemId)
    return Registry.GetByItemId(itemId) ~= nil
end

return Registry
