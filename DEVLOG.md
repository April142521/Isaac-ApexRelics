# Apex Relics 开发与排错日志

## 已知坑与约束

1. `content/items.xml` 须内联 `quality="4" tags="quest" cache="all"` 且省去手动 `id`（禁建 `items_metadata.xml`）；`content/itempools.xml` 根节点严格区分大小写须为 `<ItemPools></ItemPools>` 保持空节点；`content/giantbook.xml` 须用 `<giantbook anm2root="..."><entry .../></giantbook>`。
2. EID `addIcon` 为 8 参数 `(shortcut, anim, frame, w, h, leftOffset, topOffset, sprite)`；ANM2 `Sprite:SetFrame` 按完整时间轴帧数取模而非关键帧数。
3. 实体追踪须用 `Utils.GetEntityKey`（`GetPtrHash:InitSeed`）+ `Exists()` 而非 userdata 引用；`pickup:GetData()` 跨房与续档清空，未付费祭坛、自然底座、已开箱与已毁赌博机须按 `tostring(InitSeed)` 持久化至 `SaveManager`。
4. 红心上限须用 `GetEffectiveMaxHearts()`（计入骨心）；满骨心受 2 伤后仍留空骨心存活，致死判定总血量应计为 `hearts + soulHearts + boneHearts`。
5. 妈妈终焉祭坛须同时匹配 `BossType = 6` 与 `89` 并排除贪婪/回溯；`MC_PRE_PICKUP_MORPH` 返回表须严格 3 项且 `PoolManager` 用 `CallbackPriority.LATE`。
6. Repentance+ 的 `MC_POST_TRIGGER_COLLECTIBLE_REMOVED` 新增第 4 参数 `isWisp`，必须忽略 `isWisp == true`；巨型马药丸带 `PILL_GIANT_FLAG = 2048`，判断金药丸前须 `% 2048`。
7. 圣斗篷碎裂须按帧间 `GetCollectibleEffectNum(COLLECTIBLE_HOLY_MANTLE)` 跌落检测，`DAMAGE_IGNORE_ARMOR = 1 << 30`；`MC_PRE_PLAYER_TAKE_DMG` 在玩家无敌帧/无敌道具期间仍会触发，须先校验 `IsInvincible()` 与 `GetDamageCooldown() > 0`。
8. 离线测试引擎 `fengari` 为 32 位有符号整数（避开 `>=31` 位移）且 JSON 数字键转字符串（存档映射键一律 `tostring(id)`）。
9. 屏幕渲染坐标须用 `WorldToScreen(pos) + renderOffset - room:GetRenderScrollOffset()` 并跳过 `RENDER_WATER_REFLECT`；`Isaac.Spawn(ENTITY_TEAR)` 须设 `Height = -23.75` 防落地即碎，消弹一律用 `proj:Remove()`。
10. 真机启动与续档按 `MC_POST_NEW_ROOM → MC_POST_NEW_LEVEL → MC_POST_GAME_STARTED` 顺序触发，禁止在 `MC_POST_GAME_STARTED` 盲清房间基线状态；续档与沙漏回滚后须在 `MC_POST_PEFFECT_UPDATE` 同步差量缓存。
11. `MC_PRE_USE_PILL` 真实参数序为 `(pillEffect, pillColor, player, useFlags)`，且 `MC_PRE_USE_PILL`/`MC_PRE_USE_CARD` 返回 `true` 取消原版执行时不会消耗口袋槽，须在 `USE_OWNED & ~USE_MIMIC`（排除金药丸）下显式清空主槽 0。
12. `MC_ENTITY_TAKE_DMG` 伤害倍率放大在 REPENTOGON（含 `1.0.12e` 与 `Rep+`）应直接返回 `{ Damage = ... }` 原地修改，禁止取消后重派 `TakeDamage` 导致双触发或丢失第 7 参数 `extraSource`。
13. `EntityLaser.ShootAngle(..., player)` 默认追踪玩家，需定点停留在目标处时必须立即设置 `beam.DisableFollowParent = true`；激光受击 `source.Entity` 常为玩家本体，须同时校验 `extraSource` 与非连锁激光状态。
14. 原版枚举易错拼写与含义：`TearVariant.SCHYTHE = 8`、`CollectibleType.COLLECTIBLE_MOMS_CONTACTS = 110`、`EntityFlag.FLAG_FRIENDLY = 1 << 29`、`GridEntityType.GRID_ROCKB = 3` 为不可破坏金属块。
15. `AddInnateCollectible` 跨退出不持久化且无 `GetInnateCollectibleNum`（`1.0.12e` 须经 `GetCollectibleNum(id,false,false)-GetCollectibleNum(id,false,true)` 计数且禁传负数给未持有项，`Rep+` 走 `GetInnateCollectibleCount`/`RemoveInnateCollectible`）；`MC_PRE_PICKUP_MORPH` 无可选过滤参数须传 `nil`；`MC_POST_FIRE_BONE_CLUB` 仅生成骨棒时触发（挥/抛须走 `MC_POST_KNIFE_UPDATE`）；热续档前须在 `MC_PRE_GAME_EXIT` 复位 `gameStarted`。

## 变更与排错记录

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
