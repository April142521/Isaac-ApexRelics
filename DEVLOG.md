# Apex Relics 开发与排错日志

## 已知坑与约束

1. `content/items.xml` 须内联 `quality="4" tags="quest" cache="all"` 并配 `deathanm2="gfx/death_items.anm2"` 与模块内 `id="1".."34"`（映射到 0-indexed 暂停/死亡 16×16 图标帧，不冲突原版/他 Mod，禁建 `items_metadata.xml`）；`content/itempools.xml` 根节点须为 `<ItemPools></ItemPools>` 保持空节点；`content/giantbook.xml` 须用 `<giantbook anm2root="..."><entry .../></giantbook>`。
2. EID `addIcon` 为 8 参数 `(shortcut, anim, frame, w, h, leftOffset, topOffset, sprite)`；ANM2 `Sprite:SetFrame` 按完整时间轴帧数取模而非关键帧数。
3. 实体追踪须用 `Utils.GetEntityKey`（`GetPtrHash:InitSeed`）+ `Exists()` 而非 userdata 引用；`pickup:GetData()` 跨房与续档清空，未付费祭坛、自然底座、已开箱与已毁赌博机须按 `tostring(InitSeed)` 持久化至 `SaveManager`。
4. 红心上限须用 `GetEffectiveMaxHearts()`（计入骨心），致死总血量计为 `hearts + soulHearts + boneHearts`；`MC_PRE_TRIGGER_PLAYER_DEATH` 无 `customtags="revive"` 返回 `false` 会删档，锁血须同步拦截并给 `MC_POST_PLAYER_ADD_HEARTS` 加重入守卫。
5. 妈妈终焉祭坛须同时匹配 `BossType = 6` 与 `89` 并排除贪婪/回溯；`MC_PRE_PICKUP_MORPH` 返回表须严格 3 项且 `PoolManager` 用 `CallbackPriority.LATE`。
6. Repentance+ 的 `MC_POST_TRIGGER_COLLECTIBLE_REMOVED` 新增第 4 参数 `isWisp`（须忽略）；巨型药丸带 `PILL_GIANT_FLAG = 2048` 判金药丸前须 `% 2048`；`MC_PRE_USE_PILL` 实参序 `(pillEffect, pillColor, player, useFlags)`，且 `MC_PRE_USE_PILL`/`MC_PRE_USE_CARD` 返回 `true` 取消时不扣槽须在 `USE_OWNED & ~USE_MIMIC` 显式清主槽 0。
7. 圣斗篷碎裂须按帧间 `GetCollectibleEffectNum(COLLECTIBLE_HOLY_MANTLE)` 跌落检测，`DAMAGE_IGNORE_ARMOR = 1 << 30`；`MC_PRE_PLAYER_TAKE_DMG` 在玩家无敌帧/无敌道具期间仍会触发，须先校验 `IsInvincible()` 与 `GetDamageCooldown() > 0`。
8. 离线测试引擎 `fengari` 为 32 位有符号整数（避开 `>=31` 位移）且 JSON 数字键转字符串（存档映射键一律 `tostring(id)`）。
9. 屏幕渲染坐标须用 `WorldToScreen(pos) + renderOffset - room:GetRenderScrollOffset()` 并跳过 `RENDER_WATER_REFLECT`；`Isaac.Spawn(ENTITY_TEAR)` 须设 `Height = -23.75`，`Isaac.Spawn(ENTITY_EFFECT)` 返回基类 `Entity` 写 `.Scale`/`.Timeout` 前须 `:ToEffect()`，`ResolveOwnerPlayer` 访问 `.Player` 前须 `:ToFamiliar()`，消弹一律 `proj:Remove()`。
10. 真机启动与续档按 `MC_POST_NEW_ROOM → MC_POST_NEW_LEVEL → MC_POST_GAME_STARTED` 顺序触发，禁止在 `MC_POST_GAME_STARTED` 盲清房间基线状态；续档与沙漏回滚后须在 `MC_POST_PEFFECT_UPDATE` 同步差量缓存。
11. LuaBridge 构造类（`EntityRef`、`BitSet128`、`Vector`、`Color`、`Sprite`、`RNG`）在真机均为带 `__call` 元表的 `table` 而非 `function`，严禁 `type(...) == "function"`（统一走 `Utils.MakeEntityRef` 与 `_G.BitSet128 ~= nil`）。
12. `MC_ENTITY_TAKE_DMG` 为 6 参 `(_,ent,amt,flags,src,_cd,extraSrc)`，改伤返回 `{ Damage = ... }`，而 `1.0.12e` 丢弃 `extraSrc`（激光折射走 `MC_POST_LASER_COLLISION`，格洛鞭伤 `Source` 为玩家）；`MC_EVALUATE_FAMILIAR_MULTIPLIER` 须设 `CallbackPriority.EARLY` 并守卫 `type(arg1) == "number"`。
13. `EntityLaser.ShootAngle(..., player)` 定点停留须设 `DisableFollowParent = true` 并调 `RecalculateSamplesNextUpdate()`；`MC_PRE_FAMILIAR_COLLISION` 返回 `true` 才干净忽略碰撞，`MC_PRE_PLAYER_COLLISION`/`MC_ENTITY_TAKE_DMG` 严禁提前设玩家无敌帧（移至 `MC_POST_PLAYER_COLLISION` 并按 `colliderKey` 兼容一击必杀）。
14. 原版真名与陷阱：`TearVariant.SCHYTHE = 8`、`COLLECTIBLE_MOMS_CONTACTS = 110`、`FLAG_FRIENDLY = 1 << 29`、`GRID_ROCKB = 3`、`GetActiveMaxCharge(slot)`、`grid:GetVariant()`、合成主动传 `slot = -1`；`GetCollectiblesFromPool` 含 `weight<=0` 与未解锁项，`ENTITY_DARK_ESAU` 带 `FLAG_NO_STATUS_EFFECTS` 无视冰冻，`PLAYER_THESOUL_B` 须经 `GetMainTwin()` 读骨骸背包。
15. `AddInnateCollectible` 不持久化且双版本计数 API 不同；`EntityPlayer:AddLocust` 双版本均返回 `void`（须在 `MC_FAMILIAR_INIT` 同步捕获且禁回退 `Isaac.Spawn`）；`MC_POST_PLAYER_GET_MULTI_SHOT_PARAMS` 在 `Rep+` 更名故改走 `MC_POST_FIRE_TEAR`；`MC_PRE_PICKUP_MORPH` 过滤参传 `nil`，骨棒挥抛走 `MC_POST_KNIFE_UPDATE`，退出在 `MC_PRE_GAME_EXIT` 复位 `gameStarted`。

## 变更与排错记录

- **2026-12-29｜Phase 3B 里角色收官 #27/#29–#34 实装、全 34 角色完结与双轮终审（v1.0.0）**
  - 完成最后 7 位里角色遗物（#27 里伊甸、#29 里莉莉丝、#30 里店长、#31 里亚玻伦、#32 里遗骸、#33 里伯大尼、#34 里雅各）、补齐双版本 Mock、全 34 角色接入 `main.lua` 并升至 `v1.0.0`（新增 `test_e2e_phase3b.lua`）。
  - 两轮独立真机对照审查共闭环 10 Critical + 8 Important 缺陷：修复 `Isaac.Spawn(ENTITY_EFFECT)` 缺 `:ToEffect()` 崩溃（含 #05/#22/#25 顺查）、`ResolveOwnerPlayer` 缺 `:ToFamiliar()`、里伊甸同步锁血与 `MC_POST_PLAYER_ADD_HEARTS` 重入防护、里莉莉丝 `ai_umbilical_baby` 6 参真签名与第 5 鞭碰撞先触发取消冗余原版伤、里店长/里伊甸池过滤 `weight>0` 与 `isUnlocked` 及 6 联射双版本一致、里亚玻伦空返回 `AddLocust` 同步捕获与续档/联机隔离、里遗骸双生体祭坛与移速映射、里雅各无视冰冻改帧钉死与双面弹反。
  - 全量验证通过：`validate_mod.py`、`1.0.12e`（48/48 套件 334/334）、`repentance_plus`（48/48 套件 334/334）与 `build.ps1`（`ApexRelics-v1.0.0.zip`，94/94 POSIX 项，0 禁用项）。

- **2026-12-29｜Phase 3A 里角色第一批 #19/#21–#26 实装与多轮终审修复（v0.4.0）**
  - 完成 7 位里角色遗物（#19 里抹大拉、#21 里犹大、#22 里小蓝人、#23 里夏娃、#24 里参孙、#25 里阿撒泻勒、#26 里拉撒路）、补齐 `Utils.MakeEntityRef`/`PointToSegmentDistance` 与双版本 Mock，接入 `main.lua` 累计 27/34 并升至 `v0.4.0`（含 `test_e2e_phase3a.lua`）。
  - 三轮独立真机对照审查共闭环 13 Critical + 12 Important 缺陷：统一 15 模块修复 LuaBridge 可调用表 `EntityRef`/`BitSet128` 失效；修正里抹大拉碰撞无敌帧时机与一击必杀兼容、里犹大 `GetActiveMaxCharge` 与延后返充、里小蓝人 `GRID_POOP` 落地承接防自反应及续档自然便便快照、里夏娃碰撞返回值/`1.0.12e` 乘区回调与联机续档守卫、里参孙 `slot=-1` 与沙漏归零回滚、里阿撒 `1.0.12e` 折射防递归与无害血雾、里拉撒路续档防叠加与房间清场自动翻转隔离。
  - 全量验证通过：`validate_mod.py`、`1.0.12e`（40/40 套件 288/288）、`repentance_plus`（40/40 套件 288/288）与 `build.ps1`（`ApexRelics-v0.4.0-phase3a.zip`，87/87 POSIX 项，0 禁用项）。

- **2026-12-29｜Phase 2B 表角色 #10/#12–#17 补齐、统一基础属性与双轮终审修复（v0.3.0）**
  - 新增 `scripts/core/base_stats.lua` 与全 34 角色 `registry.lua` 精准手感基础属性及 EID 绿字首行；补齐剩余 7 位表角色（#10 伊甸、#12 莉莉丝、#13 店长、#14 亚玻伦、#15 遗骸、#16 伯大尼、#17 雅各与以扫），全部 17 位表角色完结并升级 `v0.3.0`（20/34）。
  - 双轮独立审查共修复 6 Critical + 7 Important 真机问题：封装双版本 `Compat` 隐藏道具读写与沙漏回收、修正 `MC_PRE_PICKUP_MORPH` 过滤参数、过滤伊甸隐藏 `DAMOCLES_PASSIVE`/锁定项并增 `floorGen` 与 `PoolManager.WithSuppressedAscension`、骨棒挥/抛迁移 `MC_POST_KNIFE_UPDATE`、伯大尼退房/退出守卫与防三叠伤/防续档翻倍血量、雅各以扫消除 60-FPS 缓存循环、联机虚空归属与热续档 `MC_PRE_GAME_EXIT` 复位。
  - 全量验证通过：`validate_mod.py`、`1.0.12e`（32/32 套件 239/239）、`repentance_plus`（32/32 套件 239/239）与 `build.ps1`（`ApexRelics-v0.3.0-normal-complete.zip`，80/80 POSIX 项，0 禁用项）。

- **2026-12-27｜Phase 2A 表角色 #3–#9 实装与终审修复（v0.2.0）**
  - 提炼共享层 `scripts/core/utils.lua`、补齐双版本 Mock 并完成 7 位表角色遗物（#3 该隐、#4 犹大、#5 小蓝人、#6 夏娃、#7 参孙、#8 阿撒泻勒、#9 拉撒路），`main.lua` 累计接入 13 位角色并升级 `v0.2.0`。
  - 终审修复波次一次性解决 3 Critical + 9 Important 真机问题：`COLLECTIBLE_MOMS_CONTACTS` 拼写、药丸/卡牌取消不扣槽漏洞、阿撒连锁激光 `DisableFollowParent`、毁损赌博机跨房重复刷奖、三模块迁移原生 `{ Damage = ... }` 返回、拉撒路无敌帧与满骨心误触发、犹大黑市杂物计数与 `AutoUpdatePrice` 泄漏、夏娃魂心误触渡鸦及参孙误拆金属块。
  - 全量验证通过：`validate_mod.py`、`1.0.12e`（23/23 套件 203/203）、`repentance_plus`（23/23 套件 203/203）与 `build.ps1`（`ApexRelics-v0.2.0-phase2a.zip`，72/72 POSIX 项，0 禁用项）。

- **2026-12-27｜真机首启修复：`itempools.xml` 根节点大小写崩溃**
  - 现象：纯忏悔 `v1.7.9b.J835` + REPENTOGON `1.0.12e` 首次启动时触发 `[ASSERT] Could not find root node 'ItemPools'` 并写 minidump 闪退。
  - 根因：原版引擎解析 `content/itempools.xml` 严格匹配 PascalCase 根节点 `ItemPools`，而先前误写为小写 `<itempools />` 且校验器未拦截。
  - 解法：将 `content/itempools.xml` 改为 `<ItemPools></ItemPools>`，收紧 `tools/validate_mod.py` 大小写校验，重打包并重部署，全量校验与 130/130 双版本测试通过。

- **2026-12-27｜最终审查修复波次（3 Critical + 7 Important）**
  - 修复祭坛/自然底座 `GetData()` 跨房与读档丢失、莉莉丝梦魔/游魂斗篷误献祭、里该隐长按 8→0 合成与 `GetBagOfCraftingContent()` 被遮蔽等 3 项严重缺陷。
  - 修复滚屏渲染偏移与水面倒影跳过、祭坛符文 Z-Order、光环 ANM2 旋转抖动、`MC_PRE_PICKUP_MORPH` 3 元素返回与优先级、骰子房 0-indexed `DICE_FLOOR`、跨角色遗物收集守卫、消弹 `Remove()`、生成泪 `Height` 及 `build.ps1` POSIX ZIP 校验。
  - 双版本全量验证通过：`validate_mod.py`、`1.0.12e`（130/130）、`repentance_plus`（130/130）与 `build.ps1`（64/64 POSIX 项）。

- **2026-12-27｜Phase 0+1 垂直切片交付（v0.1.0）**
  - 完成 REPENTOGON `1.0.12e` 与 `Rep+` 双版本核心框架（`compat`、`registry`、`save_manager`、`pool_manager`、`altar_manager`、`q5_vfx`、`eid_integration`、`mcm_config`）、34 件像素资产及 6 个首批遗物（#1 以撒、#2 抹大拉、#11 游魂、#18 里以撒、#20 里该隐、#28 里游魂）。
  - 修复 `run_tests.js --all` 发现规则以覆盖全部 `test_*.lua` 与 `*_spec.lua` 并去重，新增 `tests/test_e2e_vertical_slice.lua` 端到端回归与 `build.ps1` 发布打包校验。
  - 关键产物：`main.lua`、`scripts/core/*.lua`、`scripts/items/{normal,tainted}/*.lua`、`build.ps1`、`../archives/ApexRelics-v0.1.0-vertical-slice.zip`。
