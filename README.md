<p align="center">
  <img src="docs/assets/banner.png" alt="Apex Relics — 34 Character-Exclusive Quality 5 Relics" width="100%" />
</p>

<h1 align="center">Apex Relics · 终焉遗物</h1>

<p align="center">
  <b>《以撒的结合》全 34 位表里角色专属 Quality 5 灵魂绑定遗物 Mod</b><br/>
  <b>34 Character-Exclusive Quality 5 Soulbound Relics for The Binding of Isaac</b>
</p>

<p align="center">
  <a href="https://github.com/April142521/Isaac-ApexRelics/releases"><img src="https://img.shields.io/badge/version-v1.0.0-b91c3c?style=flat-square" alt="Version v1.0.0" /></a>
  <img src="https://img.shields.io/badge/characters-34%20%2F%2034-7c3aed?style=flat-square" alt="34/34 Characters" />
  <img src="https://img.shields.io/badge/REPENTOGON-1.0.12e%20%26%20Rep%2B-d97706?style=flat-square" alt="REPENTOGON Dual Compatible" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2563eb?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="#简体中文">简体中文</a> ·
  <a href="#english">English</a> ·
  <a href="#全-34-件遗物一览--complete-34-relic-catalog">34 件遗物图鉴 / Relic Catalog</a> ·
  <a href="#安装指南--installation">安装 / Install</a> ·
  <a href="#反馈与开发--feedback--development">反馈与开发 / Dev</a>
</p>

---

## 简体中文

**Apex Relics（终焉遗物）** 为《以撒的结合》全部 **34 位角色**（17 位表角色 + 17 位里角色）量身打造了各自独一无二的 **Quality 5（五级）灵魂绑定被动遗物**。

每一件遗物都并非简单堆叠数值，而是围绕该角色最核心的招牌机制进行质变重构，并附带契合手感的专属基础属性、独立的紫金圣物光环、觉醒巨书演出、EID 原生红金 **`- [5]`** 品质盾牌，以及暂停菜单「我的东西!」/ 死亡遗书 / 主菜单图鉴的完整 `16×16` 像素图标。

### 核心特色
- **全 34/34 角色专属机制重塑**：从以撒的“重随镌刻成长”、阿撒泻勒的“短硫磺火魔翼冲刺与全房引爆”，到里伊甸的“+1 升阶重随与锁血保护”、里拉撒路的“双面实时投影与无敌翻面”、里雅各的“黑以扫炼狱火径与双面铁索弹反”，每一位角色都有独立设计的完整玩法循环。
- **灵魂绑定，零卡池污染**：所有遗物均标记 `tags="quest"` 且静态道具池保持为空，绝不会在非对应角色的卡池或 D4/D100 重随中错乱出现（含里以撒不占 8 格栏位、里伊甸永不重随）。
- **双轨获取与终焉祭坛保底**：
  - **自然升格**：在角色契合的高阶道具池（天使/恶魔/隐藏/星象/商店/宝箱等）以极低概率直接升格出现。
  - **妈妈终焉祭坛（保底）**：击败深渊之母（Mom）后，若本局尚未获得专属遗物，在 Boss 房生成专属紫金符文祭坛，根据角色类型动态结算代价（献祭随机非任务被动 / 不致死心之代价 / 金币代价 / 游魂系无伤试炼免费），**绝不致死、绝不吞掉任务道具**。
- **完整的视觉与 UI 生态**：
  - 紫金星辉光环、祭坛符文底座、觉醒巨书动画与定制音效。
  - 原生兼容 **External Item Descriptions (EID)**：全 34 件中英双语说明、绿字基础属性首行、动态祭坛代价提示，以及直接替换标题栏 4 级图标的红金 **`[5]`** 品质盾牌。
  - 原生兼容 **Mod Config Menu (MCM)**：可自由开关终焉祭坛、调节自然出现倍率（低 / 标准 / 高）、开关觉醒巨书动画。
  - 内置 `deathanm2` 缩略图集：在暂停菜单「我的东西!」、死亡遗书和图鉴页正常显示专属图标而非 `[?]`。
- **双版本原生兼容**：同时支持 **纯忏悔（Repentance v1.7.9b + REPENTOGON 1.0.12e）** 与 **Repentance+（REPENTOGON）**，本地 48 套自动化测试（334 项用例）在双版本引擎画像下全绿通过。

### 前置依赖与推荐搭配
| 类型 | Mod / 框架 | 说明 |
| :--- | :--- | :--- |
| **必需** | **[REPENTOGON](https://repentogon.com/)** | 支持 Repentance `1.0.12e` 及 Repentance+ 版本 |
| **强烈推荐** | **External Item Descriptions (EID)** | 显示中英双语效果说明、红金 `[5]` 品质盾牌与祭坛代价 |
| **推荐** | **Mod Config Menu Pure (MCM)** | 游戏内调整出现率、终焉祭坛与巨书动画开关 |

---

## English

**Apex Relics** introduces **34 exclusive Quality 5 soulbound passive relics**—one bespoke endgame relic crafted specifically for every single Normal (17) and Tainted (17) character in *The Binding of Isaac*.

Rather than generic stat sticks, every relic deepens and transforms its character's signature playstyle, backed by curated base stats, custom golden-violet aura VFX, an Awakening Giantbook & audio chime, a native crimson-gold **`[5]`** quality shield in EID, and full `16×16` Pause Menu ("My Stuff!") / Last Will / Collection Page icons.

### Highlights
- **34 / 34 Bespoke Character Relics**: Every Normal and Tainted character has an exclusive mechanic tailored to their identity—such as Isaac's reroll stat engraving, Azazel's Brimstone dash & cross-room detonation, T. Eden's +1 quality-biased rerolls with HP lock, T. Lazarus's dual-form live projection, and T. Jacob's hellfire Dark Esau & Chain Parry.
- **Soulbound & Zero Pool Pollution**: All 34 relics carry `tags="quest"` with an empty static `itempools.xml`, ensuring zero cross-character leaks and full protection from rerolls (never consumes one of T. Isaac's 8 slots; never rerolled on T. Eden).
- **Natural Ascension + Mom's Apex Altar**:
  - **Ultra-Rare Natural Ascension**: Small chance to ascend natural pedestals inside each character's thematic rare pools.
  - **Mom's Apex Altar (Pity System)**: After defeating Mom without yet owning your relic, an Apex Altar spawns with character-appropriate dynamic pricing (1 random non-quest passive / non-lethal heart cost / coin cost / free for fragile characters after trial)—**never lethal and never sacrifices quest items**.
- **Full UI, EID & MCM Polish**:
  - Golden-violet pedestal aura, altar rune circle, Awakening Giantbook, and custom WAV SFX.
  - **External Item Descriptions (EID)**: Full bilingual EN/CN text, green stat summary line, live altar cost preview, and a custom **`Quality5`** crimson-gold shield replacing the vanilla `4` badge.
  - **Mod Config Menu (MCM)**: Toggle Mom's Apex Altar, adjust Natural Spawn Rate (`Low` / `Standard` / `High`), and toggle the Awakening Giantbook.
  - Custom `deathanm2` spritesheet so all 34 relics render real icons (never `[?]`) in the Pause Menu, Death Screen, and Collection Page.
- **Dual-Version Engine Parity**: Built and verified across both **Repentance (`v1.7.9b + REPENTOGON 1.0.12e`)** and **Repentance+ (REPENTOGON)** with 48 automated test suites (334 tests) passing on both profiles.

### Requirements & Recommended Mods
- **Required**: **[REPENTOGON](https://repentogon.com/)** (`1.0.12e` for Repentance, or REPENTOGON for Repentance+)
- **Highly Recommended**: **External Item Descriptions (EID)**
- **Recommended**: **Mod Config Menu Pure (MCM)**

---

## 安装指南 / Installation

### Steam Workshop（推荐 / Recommended）
订阅 Steam 创意工坊页面后在游戏内 Mod 列表启用即可（请确保已正确安装 REPENTOGON）。
Subscribe on Steam Workshop and enable **Apex Relics** in the in-game Mods menu (with REPENTOGON installed).

### 手动安装 / Manual Installation (GitHub Release)
1. 前往 [Releases](https://github.com/April142521/Isaac-ApexRelics/releases) 下载最新 `ApexRelics-v1.0.0.zip`。
2. 解压至游戏 Mod 目录，确保目录结构为：
   `<The Binding of Isaac Rebirth>/mods/ApexRelics/main.lua`
3. 启动游戏并确认 **Apex Relics** 已启用。

---

## 全 34 件遗物一览 / Complete 34-Relic Catalog

### 表角色 / Normal Characters (#01 – #17)

| # | 图标 | 角色 / Character | 遗物名称 / Relic | 基础属性 / Base Stats | 核心机制 / Core Mechanic |
| :-: | :-: | :--- | :--- | :--- | :--- |
| 01 | <img src="resources/gfx/items/collectibles/collectibles_apex_01_genesis_die.png" width="32" /> | 以撒 / Isaac | **创世之骰**<br/>*Genesis Die* | +0.5 射速, +1 幸运 | 主动重随按被替换品质永久铭刻属性成长，同底座连重随品质保底递增；Boss 房无伤返 3 充能。 |
| 02 | <img src="resources/gfx/items/collectibles/collectibles_apex_02_chalice_of_overflow.png" width="32" /> | 抹大拉 / Magdalene | **圣血溢杯**<br/>*Chalice of Overflow* | +0.25 移速, +1 红心容器 | 满红心仍可拾取红心注入溢流槽永久叠圣血；战斗周期释放消弹圣环，治疗主动引爆全屏震波。 |
| 03 | <img src="resources/gfx/items/collectibles/collectibles_apex_03_loaded_signet.png" width="32" /> | 该隐 / Cain | **千王指环**<br/>*Loaded Signet* | +1.5 射程, +2 幸运 | 幸运触发率与收益翻倍；赌博/药丸/卡牌/宝箱负面转正；高幸运射出 2.5× 全特效爆币金泪。 |
| 04 | <img src="resources/gfx/items/collectibles/collectibles_apex_04_thirty_pieces.png" width="32" /> | 犹大 / Judas | **三十银币**<br/>*Thirty Pieces* | +0.5 射速, +0.15 移速, +1 黑心 | 战斗房标记背叛者击杀掉银币叠伤；恶魔房/黑市双轨金币购货，每次交易永久加暴击与恶魔率。 |
| 05 | <img src="resources/gfx/items/collectibles/collectibles_apex_05_crown_of_asphyxia.png" width="32" /> | 小蓝人 / ??? | **窒息王冠**<br/>*Crown of Asphyxia* | +0.5 射速, +2 魂心 | 生成/摧毁便便释放幽蓝窒息域与强化蓝蝇；每毁 3 坨凝结魂心或永恒蓝蝇；魂心赋予穿透冰裂。 |
| 06 | <img src="resources/gfx/items/collectibles/collectibles_apex_06_core_of_the_forbidden.png" width="32" /> | 夏娃 / Eve | **禁果之核**<br/>*Core of the Forbidden* | +1 伤害, +0.5 射速, +0.15 移速 | 主动耗半红心孵本层猩红渡鸦；≥5 渡鸦泪弹化作穿透血镰；每 12 杀反哺半红心形成永动循环。 |
| 07 | <img src="resources/gfx/items/collectibles/collectibles_apex_07_pillars_of_gaza.png" width="32" /> | 参孙 / Samson | **锁链断柱**<br/>*Pillars of Gaza* | +0.5 射速, +1 红心容器 | 受伤引爆碎地形消弹晕敌冲击波；嗜血附带碎石分裂弹，满怒进房全敌易伤；换层沉淀一半怒火。 |
| 08 | <img src="resources/gfx/items/collectibles/collectibles_apex_08_wings_of_gehenna.png" width="32" /> | 阿撒泻勒 / Azazel | **炼狱折翼**<br/>*Wings of Gehenna* | +0.5 射速, +2 射程 | 短硫磺火期间魔翼冲刺惯性与焚弹光环；命中挂「炼狱烙印」，松手全房同步十字硫磺火连锁爆破。 |
| 09 | <img src="resources/gfx/items/collectibles/collectibles_apex_09_shroud_of_rebirth.png" width="32" /> | 拉撒路 / Lazarus | **裹尸布契约**<br/>*Shroud of Rebirth* | +0.8 伤害, +0.5 射速, +0.15 移速 | 复活返还被扣红心容器并永久吸收最高属性，释放净化死亡圣环；每层自带 1 次不死裹尸护盾。 |
| 10 | <img src="resources/gfx/items/collectibles/collectibles_apex_10_prime_seed.png" width="32" /> | 伊甸 / Eden | **原初代码**<br/>*Prime Seed* | +0.8 伤害, +0.4 射速, +0.15 移速 | 每层编译 2 件临时被动（必含 Q3–Q4）；击败本层 Boss 掉落 3 选 1 底座（留存 A/B 或只升重铸）。 |
| 11 | <img src="resources/gfx/items/collectibles/collectibles_apex_11_lantern_of_the_beyond.png" width="32" /> | 游魂 / The Lost | **往生灯笼**<br/>*Lantern of the Beyond* | +0.6 射速, +0.2 移速, +1 幸运 | 穿墙泪越穿伤害/体积/追踪越高；斗篷完好首击放幽魂波；破盾 4 秒双倍狂怒，期间 3 杀重铸斗篷。 |
| 12 | <img src="resources/gfx/items/collectibles/collectibles_apex_12_primeval_womb.png" width="32" /> | 莉莉丝 / Lilith | **万魔母胎**<br/>*Primeval Womb* | +0.6 射速, +0.15 移速 | 朋友盒复制跟班保留 1 房残影；所有跟班继承全泪弹特效并获 1.35× 增伤；跟班越多击杀充能越高。 |
| 13 | <img src="resources/gfx/items/collectibles/collectibles_apex_13_midas_vault.png" width="32" /> | 店长 / Keeper | **贪婪金库**<br/>*Midas Vault* | +0.6 射速, +0.15 移速 | 金币上限 999，持币加三发倍率并破射速软上限；满血拾币装填纯金弹匣，射出产蝇爆币点金弹。 |
| 14 | <img src="resources/gfx/items/collectibles/collectibles_apex_14_singularity_core.png" width="32" /> | 亚玻伦 / Apollyon | **奇点核心**<br/>*Singularity Core* | +1 伤害, +0.5 射速 | 虚空吞被动精炼全属性不浪费满移速；每吞 2 件生成微型黑洞卫星牵引碎弹并周期回放吸收主动。 |
| 15 | <img src="resources/gfx/items/collectibles/collectibles_apex_15_marrow_resonance.png" width="32" /> | 遗骸 / The Forgotten | **魂骨共鸣**<br/>*Marrow Resonance* | +1 伤害, +0.5 射速, +1 骨心 | 切换形态放消弹波并叠共鸣伤；未操控形态自动协战（骨哥自动挥棒弹反，灵魂自动齐射追踪魂泪）。 |
| 16 | <img src="resources/gfx/items/collectibles/collectibles_apex_16_codex_of_seraphim.png" width="32" /> | 伯大尼 / Bethany | **圣咏典籍**<br/>*Codex of Seraphim* | +0.5 射速, +0.15 移速, +1 红心容器 | 美德鬼火双倍血量、碎裂射追踪圣光并概率分裂；≥8 鬼火外圈融合为不占上限的炽天使大鬼火。 |
| 17 | <img src="resources/gfx/items/collectibles/collectibles_apex_17_twinbound_knot.png" width="32" /> | 雅各与以扫 / Jacob & Esau | **双子同心结**<br/>*Twinbound Knot* | +0.8 伤害, +0.5 射速, +0.15 移速 | 兄弟间灼热光链按合伤切割敌人；共享 50% 泪特效并补偿弱势方；任一受击另一人 3 秒无敌双倍反击。 |

### 里角色 / Tainted Characters (#18 – #34)

| # | 图标 | 角色 / Character | 遗物名称 / Relic | 基础属性 / Base Stats | 核心机制 / Core Mechanic |
| :-: | :-: | :--- | :--- | :--- | :--- |
| 18 | <img src="resources/gfx/items/collectibles/collectibles_apex_18_echoing_chest.png" width="32" /> | 里以撒 / T. Isaac | **回响之匣**<br/>*Echoing Chest* | +0.8 伤害, +0.5 射速, +1 幸运 | 不占 8 格栏位；满栏替换被动按品质永久铭刻成长，替换 Q3–Q4 永久生成自动射击残影星核。 |
| 19 | <img src="resources/gfx/items/collectibles/collectibles_apex_19_ardours_embrace.png" width="32" /> | 里抹大拉 / T. Magdalene | **炽爱抱拥**<br/>*Ardour's Embrace* | +0.25 移速, +1 红心容器 | 抱杀近战随总红心暴涨；撞击延长无敌帧并爆心碎波；高伤震落 Boss 临时红心且临时心增移速范围。 |
| 20 | <img src="resources/gfx/items/collectibles/collectibles_apex_20_philosophers_crucible.png" width="32" /> | 里该隐 / T. Cain | **贤者炼金炉**<br/>*Philosopher's Crucible* | +0.5 射速, +0.15 移速, +2 幸运 | 合成袋扫击概率点金升级掉落物；高价值合成触发超频炼成，绝不洗歪目标成品并附永久属性与高阶奖。 |
| 21 | <img src="resources/gfx/items/collectibles/collectibles_apex_21_nightfall_verdict.png" width="32" /> | 里犹大 / T. Judas | **夜幕裁决**<br/>*Nightfall Verdict* | +0.8 伤害, +0.2 移速, +1 黑心 | 暗影术斩杀/吞弹立即返 60–100% 充能，增伤衰减减半；冲刺留暗影残像 1 秒后 2× 延迟暗斩。 |
| 22 | <img src="resources/gfx/items/collectibles/collectibles_apex_22_elemental_cesspool.png" width="32" /> | 里小蓝人 / T. ??? | **元素化粪池**<br/>*Elemental Cesspool* | +0.5 射速, +0.15 移速, +2 魂心 | 异属性便便相遇触发元素反应（火毒熔岩爆、神圣光柱、腐蚀缓速），补给 2 枚高阶便便并短时增幅。 |
| 23 | <img src="resources/gfx/items/collectibles/collectibles_apex_23_crimson_brood.png" width="32" /> | 里夏娃 / T. Eve | **猩红母巢**<br/>*Crimson Brood* | +0.8 伤害, +0.6 射速, +1 红心容器 | 血块随存活获抗弹凝血装甲；凝血召回触发 8 秒巨型分裂血弹超载，首批重凝升格为王血卫士。 |
| 24 | <img src="resources/gfx/items/collectibles/collectibles_apex_24_berserkers_jawbone.png" width="32" /> | 里参孙 / T. Samson | **狂战士之骸**<br/>*Berserker's Jawbone* | +0.8 伤害, +0.5 射速, +0.2 移速 | 狂暴每第 3 挥/抛劈出贯穿裂地剑气与霸体盾；常态泪带骨片；狂暴结束沉淀永久攻伤并降低触发阈值。 |
| 25 | <img src="resources/gfx/items/collectibles/collectibles_apex_25_covenant_of_hemoptysis.png" width="32" /> | 里阿撒泻勒 / T. Azazel | **瘟疫血契**<br/>*Covenant of Hemoptysis* | +0.5 射速, +0.15 移速, +2 射程 | 细硫磺火命中血咒敌人升格粗激光并向邻敌折射传染血咒；击杀血咒敌留下自动补挂血咒的腐蚀血雾。 |
| 26 | <img src="resources/gfx/items/collectibles/collectibles_apex_26_hourglass_of_duality.png" width="32" /> | 里拉撒路 / T. Lazarus | **命运沙漏**<br/>*Hourglass of Duality* | +0.8 伤害, +0.5 射速, +0.15 移速 | 免费镜像双态生效，后台面 35% 伤射实时投影；主动 Flip 享 2 秒无敌+全房缓速+6 秒继承前态泪效。 |
| 27 | <img src="resources/gfx/items/collectibles/collectibles_apex_27_glitch_kernel.png" width="32" /> | 里伊甸 / T. Eden | **故障核心**<br/>*Glitch Kernel* | +1 伤害, +0.5 射速, +1 幸运 | 永不重随；受击重随偏向 +1 品质升阶（枯竭走高阶池绝不发牛奶）、全房清弹脉冲与非致死锁血保护。 |
| 28 | <img src="resources/gfx/items/collectibles/collectibles_apex_28_shattered_sanctity.png" width="32" /> | 里游魂 / T. Lost | **破碎圣光**<br/>*Shattered Sanctity* | +0.6 射速, +0.2 移速, +1 幸运 | 无伤清房叠圣光破界（Boss +3）；连 5 房无伤掉神圣卡；碎盾耗半层引爆全屏天罚真伤与 3 秒无敌。 |
| 29 | <img src="resources/gfx/items/collectibles/collectibles_apex_29_umbilical_scourge.png" width="32" /> | 里莉莉丝 / T. Lilith | **脐带鞭挞**<br/>*Umbilical Scourge* | +1 伤害, +0.5 射速, +0.15 移速 | 胎宝连鞭叠节拍增伤/射程/拉长弹道并消弹；第 5 鞭进化 2.5× 交叉双鞭十字斩与防深渊聚怪。 |
| 30 | <img src="resources/gfx/items/collectibles/collectibles_apex_30_sovereign_black_card.png" width="32" /> | 里店长 / T. Keeper | **血汗黑卡**<br/>*Sovereign Black Card* | +0.6 射速, +0.2 移速 | 购物永久叠 +5% 伤与 +0.2 射速，35% 半价/免单返现；商店追加高阶位；连捡 5 限时币 6 发穿甲金弹。 |
| 31 | <img src="resources/gfx/items/collectibles/collectibles_apex_31_plague_of_the_abyss.png" width="32" /> | 里亚玻伦 / T. Apollyon | **末日蝗灾**<br/>*Plague of the Abyss* | +1 伤害, +0.5 射速, +0.15 移速 | 深渊按品质生 1–3 只必带 5 种灾厄变异（爆破/电弧/冰霜/分裂/激光）蝗虫；每 6 杀孵本层工蜂蝗。 |
| 32 | <img src="resources/gfx/items/collectibles/collectibles_apex_32_meteoric_ossuary.png" width="32" /> | 里遗骸 / T. Forgotten | **流星骨陨**<br/>*Meteoric Ossuary* | +1 伤害, +0.2 移速, +1 骨心 | 抛骨增速穿透并引爆随距加成的陨石骨刺波；接骨进入 3 秒投掷狂潮，命中自动向最近敌人弹射一次。 |
| 33 | <img src="resources/gfx/items/collectibles/collectibles_apex_33_seal_of_solomon.png" width="32" /> | 里伯大尼 / T. Bethany | **所罗门封印**<br/>*Seal of Solomon* | +0.8 伤害, +0.5 射速, +2 魂心 | 所罗门鬼火进房回满带单次微盾；每碎 3 个融合永生所罗门核心星火；开书触发全体星火鬼火齐射。 |
| 34 | <img src="resources/gfx/items/collectibles/collectibles_apex_34_chains_of_reckoning.png" width="32" /> | 里雅各 / T. Jacob | **断罪铁索**<br/>*Chains of Reckoning* | +0.8 伤害, +0.5 射速, +0.25 移速 | 释放黑以扫留炼狱火径、2× 冲伤并掉减冷却碎片；锁定时雅各加速；每层 1 次铁索弹反保命钉死 3 秒。 |

---

## 反馈与开发 / Feedback & Development

欢迎通过 [GitHub Issues](https://github.com/April142521/Isaac-ApexRelics/issues) 提交真机 Bug 报告、数值平衡建议或联机/兼容性反馈（提交 Bug 时如能附上角色、REPENTOGON 版本与 `log.txt` 报错片段将极大帮助定位）。

### 本地验证与构建命令 / Local Verification & Build
```powershell
# 1. XML & 静态资源完整性校验 (34 passives, deathanm2, giantbook, sounds, PNGs)
py -3 tools/validate_mod.py

# 2. 双版本离线自动化测试 (48 suites, 334 tests per profile)
node tools/test-runner/run_tests.js --profile 1.0.12e --all
node tools/test-runner/run_tests.js --profile repentance_plus --all

# 3. 构建发布归档 (96 POSIX entries, excludes tests/tools/docs/DEVLOG)
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

---

<p align="center">
  Released under the <a href="LICENSE">MIT License</a> · Made for <i>The Binding of Isaac</i> &amp; REPENTOGON
</p>
