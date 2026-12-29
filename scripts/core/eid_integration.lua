-- External Item Descriptions (EID) bilingual CN/EN integration, [Q5] badge, and altar cost modifier.

local Registry = require("scripts.core.registry")
local SaveManager = require("scripts.core.save_manager")
local AltarManager = require("scripts.core.altar_manager")
local BaseStats = require("scripts.core.base_stats")

local EIDIntegration = {}

local BADGE_ANM2 = "gfx/ui/apex_q5_badge.anm2"
local QUALITY5_ICON_NAME = "Quality5"
local ICON_NAME = "ApexQ5"
local QUALITY_MODIFIER_NAME = "ApexRelicsQuality5"
local MODIFIER_NAME = "ApexRelicsAltarCost"

local DESCRIPTIONS = {
    -- Normal Characters (1-17)
    isaac = {
        en = "Active pedestal rerolls permanently engrave stat growth by the replaced item's quality (max 4 per pedestal)#Each consecutive reroll on the same pedestal raises minimum quality by +1 (up to Q4)#Clearing a Boss room hitless refunds 3 active charges",
        cn = "主动底座重随按被替换道具品质永久铭刻属性成长（单底座上限 4 次）#同一底座连续重随令下次最低品质保底 +1（最高至 Q4）#无伤清理 Boss 房返还 3 格主动充能",
    },
    magdalene = {
        en = "Allows picking up red hearts at full HP; excess healing fills the Overflow Reservoir#Every 1 full heart overflowed grants +1 permanent Sacred Blood stack (damage, tear size, radius)#Periodically emits crimson bullet-clearing rings; healing actives trigger a room-wide wave",
        cn = "满红心时仍可主动拾取红心，过量治疗注入「圣血溢流槽」#每溢出 1 颗红心永久叠 1 层圣血（增伤、泪体积与波及范围）#战斗周期释放猩红消弹圣环；治疗类主动引爆全屏圣血震波",
    },
    cain = {
        en = "Doubles luck-based tear proc chances and luck scaling#Turns negative pills, gambles, cards, and chests positive with boosted jackpots#Higher luck fires Golden Signet tears (2.5x crit, procs all owned tear effects, drops coins)",
        cn = "基于幸运的眼泪特效与随机事件触发率及幸运收益翻倍#赌博、吃药、抽卡与开箱负面转正并提升大奖率#幸运越高越频繁射出千王金泪（2.5× 暴击、必触发全泪弹特效并爆硬币）",
    },
    judas = {
        en = "Marks 1-3 enemies as Traitors per combat room; killing them drops cursed silver coins and stacks damage#Enables dual-track Devil/Black Market deals (pay 15/30 coins if affordable, else hearts)#Each betrayal deal permanently boosts crit multiplier and Devil chance",
        cn = "进战斗房标记 1–3 名背叛者，击杀掉诅咒银币并叠弑主倍率#恶魔房/黑市启用双轨交易（15/30 金币足够时优先扣钱，否则用心）#每次背叛交易永久提升暴击倍率与恶魔房开启率",
    },
    bluebaby = {
        en = "Spawning or destroying poop emits a spectral asphyxia zone and summons empowered blue flies#Every 3 poops destroyed condenses half a soul heart or an eternal fly guardian#Each soul heart grants piercing and frost-split bonuses to tears and flies",
        cn = "生成或摧毁便便释放幽蓝窒息领域并召强化蓝蝇#每摧毁 3 坨便便凝结半颗魂心或永恒蓝蝇卫士#每持有 1 颗魂心为蓝蝇与泪弹提供穿透与冰霜分裂加成",
    },
    eve = {
        en = "Every half red heart spent voluntarily spawns a floor-persistent Crimson Raven (60% damage + tears up)#At 5+ ravens tears become piercing blood scythes#Every 12 kills refunds half a red heart for endless blood-fuel loops",
        cn = "每主动消耗半颗红心孵化 1 只本层常驻猩红渡鸦（继承 60% 伤并加射速）#渡鸦 ≥5 只时泪弹化作血镰穿透弹#每击杀 12 敌反哺半颗红心",
    },
    samson = {
        en = "Taking damage triggers a room-wide pillar shockwave that breaks rocks, clears shots, and stuns enemies#Bloody Lust stacks add splitting stone-shard tears; full rage applies +50% vuln on entry#Half of rage converts to permanent damage each new floor",
        cn = "受伤立即引爆碎地形消弹的全房巨柱冲击波并击晕敌人#嗜血令泪弹分裂崩塌碎石弹；满怒进房令全敌受伤 +50%#换层将一半怒火永久沉淀为基础伤害",
    },
    azazel = {
        en = "Gains demonic wing dash momentum and a bullet-burning aura while firing Brimstone#Hits apply Infernal Marks on enemies#Releasing Brimstone detonates cross-room chained Brimstone blasts on all marked foes",
        cn = "释放短硫磺火期间获得魔翼冲刺惯性与贴脸焚弹光环#命中敌人施加「炼狱烙印」#松手瞬间所有带烙印敌人同步引爆全房十字硫磺火连锁爆破",
    },
    lazarus = {
        en = "Reviving immediately restores the sacrificed red heart container and absorbs your highest stat permanently#Triggers a purifying death ring on revival#Grants 1 non-lethal Shroud Shield per floor for risk-free cycles",
        cn = "复活后立即补回被扣的 1 颗红心容器并永久吸收最高属性#原地释放净化死亡圣环#每层额外赋予 1 次「不死裹尸护盾」",
    },
    eden = {
        en = "Each new floor compiles 2 temporary random passives (at least 1 Q3-Q4)#Defeating the floor Boss spawns a 3-choice pedestal (keep A, keep B, or upward stat reforge; pick 1)#Pick removes the other two",
        cn = "每进入新楼层临时编译 2 件随机被动（必含 1 件 Q3–Q4）#击败本层 Boss 后生成 3 选 1 互斥底座（留存 A / 留存 B / 只升不降重铸）#拾取其一其余两个消失",
    },
    lost = {
        en = "Spectral tears grow in damage, size, and homing each time they pierce obstacles or foes#First hit per room with Mantle intact fires a ghostly shockwave#Breaking Mantle triggers 4s Spectral Fury (2x speed, tears, dmg); 3 kills reforges Mantle (once per room)",
        cn = "穿墙泪每穿过障碍或敌人一次，伤害、体积与追踪递增并迸发裂片#斗篷完好进房首击放幽魂波#破盾进入 4 秒幽冥狂怒（移速/射速/伤害翻倍），期间杀 3 敌当场重铸斗篷（每房至多 1 次）",
    },
    lilith = {
        en = "Box of Friends copies persist as spectral echoes into the next room's combat#All familiars inherit your full tear effects and gain 1.35x synergy damage#Every 3 familiars raises bonus charge chance on kills",
        cn = "朋友盒复制的跟班保留 1 间房的「残影继承」#所有跟班继承玩家全部泪弹特效并获 1.35× 协同增伤#每 3 只跟班提升击杀额外充能概率",
    },
    keeper = {
        en = "Raises coin cap to 999; every 10 coins held boosts triple-shot damage and fire rate past soft cap#Picking up coins at full HP loads Gold Shells#Gold Shells turn tears into piercing Midas shots that spawn blue flies and coin showers",
        cn = "金币上限扩至 999；每持有 10 枚金币提升三发伤害倍率并突破射速软上限#满血拾币装填「纯金弹匣」#三叉泪化作穿甲点金弹（产蓝蝇、击杀爆金币雨）",
    },
    apollyon = {
        en = "Void converts passives into refined all-stat upgrades without wasting points on capped speed#Every 2 items consumed spawns a permanent mini black-hole orbital#Satellites pull shots, deal heavy contact damage, and echo absorbed actives",
        cn = "虚空吞噬被动按品质给予全属性精炼（不浪费在满移速）#每吞噬 2 件道具永久生成微型黑洞卫星#黑洞牵引碎弹、高伤碰撞并周期释放已吸收主动特效",
    },
    forgotten = {
        en = "Switching forms fires a bullet-clearing shockwave and stacks Resonance damage#Inactive body assists automatically: Forgotten swings deflecting shots; Soul fires homing spirit tears",
        cn = "切换形态释放消弹震荡波并叠「共鸣增伤」#未操控形态自动协战：骨哥挥棒弹反敌弹，灵魂悬浮齐射追踪魂泪",
    },
    bethany = {
        en = "Virtue wisps gain 2x HP, shatter into homing holy beams, and can split new wisps#With 8+ wisps, outer wisps fuse into uncapped Seraph wisps with shields and enhanced spells",
        cn = "美德鬼火血量翻倍，碎裂时化作追踪圣光束并概率分裂新鬼火#持有 ≥8 鬼火时外圈两两融合为不占上限的「炽天使大鬼火」（带微盾与强化法术）",
    },
    jacob_esau = {
        en = "Links both brothers with a searing light chain that slices enemies using combined damage#Shares 50% of tear effects and balances weaker brother's damage/tears#Taking damage grants the other 3s invincibility and double retaliation fire",
        cn = "兄弟间连接灼热羁绊光链（按两人伤害之和切割路径敌人）#实时共享 50% 泪弹特效并补偿弱势方攻速伤害#任一人受击另一人获 3 秒无敌与双倍反击弹幕",
    },

    -- Tainted Characters (18-34)
    t_isaac = {
        en = "Soulbound and does not consume one of your 8 passive slots#Replacing a passive at max capacity permanently engraves stat growth by its quality#Replacing Q3-Q4 spawns a permanent auto-firing echo star; each item ID engraves once per run",
        cn = "灵魂绑定且不占 8 格被动栏位#栏位满替换丢弃被动时按品质永久铭刻属性成长#替换 Q3–Q4 永久召 1 颗自动射击残影星核；每个道具 ID 每局至多铭刻 1 次",
    },
    t_magdalene = {
        en = "Hug melee damage scales massively with total red hearts including decaying hearts#Collisions extend i-frames and trigger heartbreak shockwaves#Heavy damage against bosses shakes loose temporary red hearts",
        cn = "近战抱杀伤害随当前全部红心（含衰减临时心）暴涨#撞击延长无敌帧并引爆心碎波#对高血敌人/Boss 累计造成伤害震落临时红心；临时心越多移速与范围越大",
    },
    t_cain = {
        en = "Bag sweeps have a chance to transmute low-tier ground pickups directly into rare variants#High-value crafts trigger Overclocked Alchemy without ever altering your target item#Grants permanent stat refinement plus bonus high-tier pickups or duplicate drops",
        cn = "合成袋扫击地面低阶掉落物时概率当场点金升格为稀有变体#高价值合成触发「超频炼成」且绝不洗歪目标成品#附赠永久属性精炼并概率额外爆高阶奖励或双份素材",
    },
    t_judas = {
        en = "Dark Arts refunds 60-100% charge on killing 1+ foe or consuming 5+ shots; damage buff decays half as fast#Leaves a shadow echo that slices again for 2x damage 1s later with contagious blasts",
        cn = "暗影术斩杀 ≥1 敌或吞噬 ≥5 弹立刻返还 60%–100% 充能，增伤衰减减半#每次冲刺留下暗影残像，1 秒后沿同轨迹补出 2× 延迟暗斩并传染影爆",
    },
    t_bluebaby = {
        en = "Different poop types trigger elemental reactions (Fire+Poison magma burst, Holy+any beam+flies, Creep/Diarrhea corrosive slow)#Each reaction grants 2 high-tier poops and a brief DPS surge",
        cn = "不同属性便便相遇触发元素大反应（火+毒熔岩爆、圣+任意光柱+苍蝇、粘液/拉稀腐蚀减速）#触发反应自动补给 2 枚高阶便便并短暂增益攻速伤害",
    },
    t_eve = {
        en = "Blood clots gain hardening armor over time to survive projectiles#Sumptorium recall triggers 8s Crimson Overdrive with giant splitting blood shots#First re-summoned clots upgrade to homing armored Royal Guards",
        cn = "血块随存活时间获凝血装甲提升抗弹生存#凝血术召回按数量触发 8 秒「猩红超载」（巨型分裂血弹）#首批重凝血块升格为双倍体型追踪「王血卫士」",
    },
    t_samson = {
        en = "Every 3rd Berserk swing/throw unleashes a room-piercing crimson shockwave and grants 1 poise shield#Normal tears carry piercing jawbone shards#Ending Berserk permanently keeps a share of kill bonuses and lowers threshold",
        cn = "狂暴每第 3 次挥击/投掷劈出贯穿裂地剑气并获 1 次霸体护盾#非狂暴期普通泪带穿透碎片#狂暴结束部分转化为永久伤害/射速并降低下次阈值",
    },
    t_azazel = {
        en = "Hitting cursed foes upgrades Brimstone and refracts forked beams to 2-3 nearby enemies, spreading Hemoptysis#Enemies killed while cursed leave corrosive mist that re-applies the curse",
        cn = "细硫磺火命中血咒敌人升格粗激光并向 2–3 名邻敌折射且传染血咒#血咒击杀留腐蚀血雾自动给路过敌人补挂血咒",
    },
    t_lazarus = {
        en = "Mirrors freely to the other form so both sides stay active#Inactive form projects 35% of its damage and fire rate to the active side#Flip grants 2s invincibility, room slow, and 6s inherited tear effects; big kills speed Flip charge",
        cn = "自动免费镜像至另一面双态生效#未出战面 35% 伤害与射速实时投影给当前面#主动 Flip 触发 2 秒无敌+全房缓速并 6 秒继承前形态泪弹特效；击杀强敌加速充能",
    },
    t_eden = {
        en = "Soulbound and never rerolled#Hit-triggered rerolls bias new items +1 quality higher (original pool first, high-tier fallback) and fire a bullet-clearing data pulse#Protects HP from dropping below pre-hit minus 1 container (min 1 heart)",
        cn = "自身灵魂绑定永不重随#受伤重随偏向品质 +1 升阶（原池优先、枯竭时高阶池兜底不发牛奶）并释放消弹数据波#启用血量保护锁（不低于受击前减 1 格且保底 ≥1 颗心）",
    },
    t_lost = {
        en = "Clearing a combat room hitless adds +1 Sanctity stack (Boss rooms +3) for major damage and slight fire rate#5 consecutive hitless rooms drops a Holy Card at your feet (resets on shield break)#Breaking Holy Mantle spends half your stacks to unleash a massive room-wide Smite + 3s invincibility",
        cn = "无伤清战斗房叠 1 层圣光破界（Boss 房 +3，大幅增伤并微加射速）#连续 5 房无伤脚下掉落 1 张神圣卡（碎盾重置连胜）#神圣护盾碎裂消耗一半层数引爆全屏天罚（消弹+巨额真伤+3 秒无敌）",
    },
    t_lilith = {
        en = "Consecutive Gello whip hits stack Whip Rhythm for higher damage, reach, and bullet-clearing arcs#Every 5th hit upgrades into a twin-whip cross slash (2.5x area crit + slight pull)",
        cn = "胎宝连续鞭击叠「连鞭节拍」递增伤害、射程与消弹血痕#每第 5 次命中进化为「双胎重鞭」（交叉双鞭 2.5× 范围暴击并小幅聚怪）",
    },
    t_keeper = {
        en = "Every shop purchase permanently grants +5% damage and +0.2 tears, with 35% chance for half-price or free cashback#Adds 1 high-tier shop pedestal slot#Picking up 5 timed enemy coins triggers 5s 6-shot piercing golden barrage",
        cn = "每买 1 件商品永久 +5% 伤害与 +0.2 射速，且 35% 概率半价/免单返现#商店追加 1 个高阶特供位#连捡 5 枚限时币触发 5 秒六发穿甲黄金散弹",
    },
    t_apollyon = {
        en = "Abyss spawns 1-3 locusts by quality, always mutated (bomb, arc, frost, split, or homing laser)#Every 6 locust kills hatches a temporary worker locust for the floor",
        cn = "深渊吸道具按品质生成 1–3 只必带灾厄变异的蝗虫（爆破/电弧/冰霜/分裂/追踪激光等）#蝗虫每击杀 6 敌孵化 1 只本层临时工蜂蝗",
    },
    t_forgotten = {
        en = "Thrown skeleton gains speed and piercing, triggering a bone meteor shockwave that scales with throw distance#Catching triggers 3s Throw Frenzy: hits ricochet once to the nearest enemy",
        cn = "抛出骨架速度与穿透大增，落地或重撞引爆随距离翻倍的骨刺陨石震波#接住骨架触发 3 秒投掷狂潮：命中后自动向最近敌人弹射一次",
    },
    t_bethany = {
        en = "Lemegeton wisps heal to full each room and gain a 1-hit ward#Every 3 broken wisps fuse into an immortal Solomon Core Star (permanent stats + starlight lasers)#Using Lemegeton triggers a coordinated volley from all wisps and stars",
        cn = "所罗门鬼火进新房回满血并带 1 层单次免伤微光膜#每碎裂 3 个融合为永生「所罗门核心星火」（永久叠属性+星辉激光）#使用所罗门之钥触发全队齐射",
    },
    t_jacob = {
        en = "Released Dark Esau leaves a burning hellfire trail, deals 2x charge damage, and drops chain-cooldown soul shards#Jacob moves faster while Esau is chained#Once per floor, Chain Parry automatically rebounds Dark Esau for 3s when you would be turned lost",
        cn = "孤魂锁链释放后的暗影以扫拖出炼狱火径，2× 冲撞伤害并掉落减冷却叠伤碎片#黑哥被锁期间雅各加速#每层 1 次「铁索弹反」自动弹开即将撞变游魂的黑哥 3 秒",
    },
}

local badgeSprite = nil

local function getGame()
    if Game ~= nil and (type(Game) == "function" or type(Game) == "table") then
        return Game()
    end
    return nil
end

local function isChinese(lang)
    return lang == "zh_cn" or lang == "zh" or lang == "zh_CN"
end

local function getActiveLanguage()
    if EID ~= nil then
        if type(EID.getLanguage) == "function" then
            local ok, lang = pcall(EID.getLanguage, EID)
            if ok and type(lang) == "string" and lang ~= "" then
                return lang
            end
        end
        if type(EID.Config) == "table" and type(EID.Config.Language) == "string" then
            return EID.Config.Language
        end
    end
    return "en_us"
end

local function getPickupData(entity)
    if not entity or type(entity.GetData) ~= "function" then
        return nil
    end
    local ok, data = pcall(function()
        return entity:GetData()
    end)
    if ok and type(data) == "table" then
        return data
    end
    return nil
end

local function findOwnerPlayer(slotKey)
    if type(slotKey) ~= "string" or slotKey == "" then
        return nil
    end
    local game = getGame()
    if not game or type(game.GetNumPlayers) ~= "function" or type(game.GetPlayer) ~= "function" then
        return nil
    end
    local count = game:GetNumPlayers()
    for i = 0, count - 1 do
        local p = game:GetPlayer(i)
        if p then
            local okParent, parent = pcall(function()
                return p.Parent
            end)
            if (not okParent or parent == nil) and SaveManager.GetPlayerSlotKey(p) == slotKey then
                return p
            end
        end
    end
    return nil
end

local function loadBadgeSprite()
    if badgeSprite ~= nil then
        return badgeSprite
    end
    if Sprite == nil then
        return nil
    end
    local ok, spr = pcall(function()
        local instance = Sprite()
        instance:Load(BADGE_ANM2, true)
        instance:Play("Idle", true)
        return instance
    end)
    if ok then
        badgeSprite = spr
    end
    return badgeSprite
end

function EIDIntegration.GetAltarCostLine(costPlan, lang)
    local cn = isChinese(lang)
    local kind = type(costPlan) == "table" and costPlan.kind or "free"
    if kind == "passive" then
        return cn
            and "{{ApexQ5}} 终焉祭坛：献祭 1 件随机非任务被动道具"
            or "{{ApexQ5}} Apex Altar: Sacrifice 1 random non-quest passive"
    elseif kind == "heart" then
        local hearts = (type(costPlan) == "table" and tonumber(costPlan.hearts)) or 0
        if hearts >= 2 then
            return cn
                and "{{ApexQ5}} 终焉祭坛：支付 1 颗红/魂心（绝不致死）"
                or "{{ApexQ5}} Apex Altar: Pay 1 red/soul heart (non-lethal)"
        elseif hearts == 1 then
            return cn
                and "{{ApexQ5}} 终焉祭坛：支付半颗心（绝不致死）"
                or "{{ApexQ5}} Apex Altar: Pay 0.5 heart (non-lethal)"
        else
            return cn
                and "{{ApexQ5}} 终焉祭坛：免费（残血保护）"
                or "{{ApexQ5}} Apex Altar: Free (low-HP protection)"
        end
    elseif kind == "coins" then
        local coins = (type(costPlan) == "table" and tonumber(costPlan.coins)) or 30
        return cn
            and string.format("{{ApexQ5}} 终焉祭坛：支付 %d 金币", coins)
            or string.format("{{ApexQ5}} Apex Altar: Pay %d coins", coins)
    elseif kind == "coins_and_passive" then
        local coins = (type(costPlan) == "table" and tonumber(costPlan.coins)) or 0
        return cn
            and string.format("{{ApexQ5}} 终焉祭坛：清空 %d 金币并献祭 1 件随机非任务被动", coins)
            or string.format("{{ApexQ5}} Apex Altar: Spend all %d coins + sacrifice 1 random non-quest passive", coins)
    elseif kind == "coins_all" then
        local coins = (type(costPlan) == "table" and tonumber(costPlan.coins)) or 0
        if coins > 0 then
            return cn
                and string.format("{{ApexQ5}} 终焉祭坛：清空当前 %d 金币", coins)
                or string.format("{{ApexQ5}} Apex Altar: Spend all %d coins", coins)
        end
        return cn
            and "{{ApexQ5}} 终焉祭坛：免费（0 金币）"
            or "{{ApexQ5}} Apex Altar: Free (0 coins)"
    end
    return cn
        and "{{ApexQ5}} 终焉祭坛：免费（已完成试炼）"
        or "{{ApexQ5}} Apex Altar: Free (trial complete)"
end

local function registerQuality5Modifier()
    if type(EID.addDescriptionModifier) ~= "function" then
        return
    end
    EID:addDescriptionModifier(
        QUALITY_MODIFIER_NAME,
        function(descObj)
            if type(descObj) ~= "table" then
                return false
            end
            if descObj.ObjType ~= EntityType.ENTITY_PICKUP or descObj.ObjVariant ~= PickupVariant.PICKUP_COLLECTIBLE then
                return false
            end
            return Registry.IsApexRelic(descObj.ObjSubType)
        end,
        function(descObj)
            descObj.Quality = 5
            return descObj
        end
    )
end

local function registerAltarModifier()
    if type(EID.addDescriptionModifier) ~= "function" then
        return
    end
    EID:addDescriptionModifier(
        MODIFIER_NAME,
        function(descObj)
            if type(descObj) ~= "table" then
                return false
            end
            if descObj.ObjType ~= EntityType.ENTITY_PICKUP or descObj.ObjVariant ~= PickupVariant.PICKUP_COLLECTIBLE then
                return false
            end
            return AltarManager.IsUnpaidAltarPickup(descObj.Entity)
        end,
        function(descObj)
            if not AltarManager.IsUnpaidAltarPickup(descObj.Entity) then
                return descObj
            end
            local data = getPickupData(descObj.Entity)
            if not data then
                return descObj
            end
            local owner = findOwnerPlayer(data.ApexOwnerSlotKey)
            local relicDef = (data.ApexOwnerRelicKey and Registry.GetByKey(data.ApexOwnerRelicKey))
                or Registry.GetByItemId(descObj.ObjSubType)
                or (owner and Registry.GetByPlayer(owner) or nil)
            local plan = owner and AltarManager.EvaluateCost(owner, relicDef) or { kind = "free" }
            local line = EIDIntegration.GetAltarCostLine(plan, getActiveLanguage())
            if type(EID.appendToDescription) == "function" then
                EID:appendToDescription(descObj, "#" .. line)
            elseif type(descObj.Description) == "string" then
                descObj.Description = descObj.Description .. "#" .. line
            elseif type(descObj.Description) == "table" then
                descObj.Description[#descObj.Description + 1] = line
            end
            return descObj
        end
    )
end

function EIDIntegration.Init(_mod)
    if EID == nil then
        return
    end

    badgeSprite = nil
    local sprite = loadBadgeSprite()
    if type(EID.addIcon) == "function" and sprite ~= nil then
        -- Match EID's native Quality0-4 inline icon spec (10x10, offset 0,0) so
        -- EID's title bar renders "Item Name - {{Quality5}}" right in place of Quality 4.
        EID:addIcon(QUALITY5_ICON_NAME, "Idle", 0, 10, 10, 0, 0, sprite)
        EID:addIcon(ICON_NAME, "Idle", 0, 10, 10, 0, 0, sprite)
    end
    if type(EID.QualityToLocustDamageMultiplier) == "table" and EID.QualityToLocustDamageMultiplier[5] == nil then
        EID.QualityToLocustDamageMultiplier[5] = EID.QualityToLocustDamageMultiplier[4] or 2
    end

    if type(EID.addCollectible) == "function" then
        for _, def in ipairs(Registry.GetAll()) do
            if type(def.itemId) == "number" and def.itemId > 0 then
                local text = DESCRIPTIONS[def.key]
                local enBody = (text and text.en) or def.subtitleEN
                local cnBody = (text and text.cn) or def.subtitleCN
                local enStats = BaseStats.FormatSummary(def.baseStats, "en")
                local cnStats = BaseStats.FormatSummary(def.baseStats, "cn")
                local enDesc = (enStats ~= "")
                    and ("{{ColorLime}}" .. enStats .. "{{CR}}#" .. enBody)
                    or enBody
                local cnDesc = (cnStats ~= "")
                    and ("{{ColorLime}}" .. cnStats .. "{{CR}}#" .. cnBody)
                    or cnBody
                EID:addCollectible(def.itemId, enDesc, def.nameEN, "en_us")
                EID:addCollectible(def.itemId, cnDesc, def.nameCN, "zh_cn")
            end
        end
    end

    registerQuality5Modifier()
    registerAltarModifier()
end

return EIDIntegration
