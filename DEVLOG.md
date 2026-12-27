# Apex Relics 开发与排错日志

## 已知坑与约束

1. `content/items.xml` 必须内联声明 `quality="4"`、`tags="quest"` 与 `cache="all"` 且省略手动 `id`，禁止再创建已废弃的 `content/items_metadata.xml`（`tags="quest"` 可阻止死证原生池污染）。
2. `content/itempools.xml` 根节点严格区分大小写，必须为 `<ItemPools></ItemPools>`（小写 `<itempools />` 会触发引擎启动 `[ASSERT]` 闪退），并保持空节点以防静态池污染。
3. `content/giantbook.xml` 必须使用原版 `<giantbook anm2root="gfx/ui/giantbook/"><entry .../></giantbook>` 结构并省略手动 `id`，否则 `Isaac.GetGiantBookIdByName` 无法解析。
4. EID 的 `EID:addIcon` 真实签名为 8 参数 `(shortcut, anim, frame, width, height, leftOffset, topOffset, sprite)`，参数错误会导致 `[Q5]` 徽标不显示。
5. ANM2 的 `Sprite:SetFrame` 按完整时间轴帧数取模而非关键帧数量索引，否则光环与祭坛动画帧会被提前截断。
6. 实体跟踪与存活校验必须用 `GetPtrHash` + `Exists()` 而非直接以 userdata 对象引用做表键，避免 Lua 包装表变化导致去重失效或误判死实体。
7. 红心上限判定必须使用 `GetEffectiveMaxHearts()`（计入骨心容器 ×2），否则带骨心角色满红心时会被误判为未满血。
8. 妈妈终焉祭坛 Boss 房判定必须同时包含 Depths 妈妈（`BossType = 6`）与陵墓妈妈（`BossType = 89`），并排除贪婪与回溯（Ascent）模式。
9. Repentance+ 中 `MC_POST_TRIGGER_COLLECTIBLE_REMOVED` 新增第 4 参数 `isWisp`，必须忽略 `isWisp == true` 以防所罗门鬼火销毁触发被动铭刻。
10. 药丸 `PillColor` 巨型马药丸带有 `PILL_GIANT_FLAG = 2048` 高位标记，判断金药丸前需先用 `% 2048` 剥离标记位。
11. 圣斗篷碎裂必须通过帧间 `GetCollectibleEffectNum(COLLECTIBLE_HOLY_MANTLE)` 跌落检测而非受击前回调，`DAMAGE_IGNORE_ARMOR` 为 `1 << 30`。
12. 离线测试引擎 `fengari` 仅支持 32 位有符号整数移位且 JSON 会将数字键转为字符串，位运算需避开 `>=31` 位移并用 `tostring(id)` 做存档字典键。
13. `pickup:GetData()` 在退出/重进房间与 Save & Continue 后清空，未付费祭坛与自然底座归属必须以 `tostring(InitSeed)` 持久化至 `SaveManager` 并在初始化/碰撞/渲染时还原。
14. `MC_PRE_PICKUP_MORPH` 返回表须严格为 3 项 `{type, variant, subType}`（禁止尾随 `nil` 触发 `lua_rawlen` 异常），`PoolManager` 以 `CallbackPriority.LATE` 注册避免抢先截断创世之骰。
15. 屏幕渲染坐标须用 `WorldToScreen(pos) + renderOffset - room:GetRenderScrollOffset()` 并跳过 `RENDER_WATER_REFLECT`，`Isaac.Spawn(ENTITY_TEAR)` 需显式设 `Height = -23.75` 防落地即碎。

## 变更与排错记录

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
