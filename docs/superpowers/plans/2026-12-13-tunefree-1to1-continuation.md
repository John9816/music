# DuckMusic 手机界面对齐续作

> 使用 executing-plans 按交接中的 Gap 顺序推进，每项完成后记录验证与 checkpoint。

**Goal:** 完成交接文档中尚未完成的手机布局和控件对齐。

**Architecture:** 继续使用现有 Flutter 控件、PlayerController 与 SettingsController。Android 按已采集的 4.3.9 真机规格调整，桌面布局沿用当前结构；搜索保留原页面，通过顶栏进入。

**Tech Stack:** Flutter / Dart / widget tests / ADB。

**Spec:** `docs/handoff/duckmusic-1to1.md` 第 4、7 节；参考截图保存在 `build/qa/tunefree-1to1-2026-12-12/phone/`。

## 约束

- 复用已完成的参考采集和基线，不复制第三方代码或资源。
- 使用交接中提供的 fallback PATH 与 CommandLineTools 环境。
- 窄屏、横屏和大字体保持可操作；每个 Gap 验证后创建 checkpoint。

## 执行项

- [x] Gap 1：`player_view.dart`，Android 31dp 顶栏、57.7/72.6dp transport、音量 SeekBar、裸工具图标和进度语义。先运行 `player_responsive_layout_test.dart` 新增音量/歌词切换用例，再修改，复验 `player_interaction_test.dart`。
- [x] Gap 2：`mobile_navigation.dart`、`home_shell.dart`，3 tab 与 `_tabToPageIndex` 映射，顶栏搜索入口。通过 shell 测试验证探索→资料库→我的和搜索返回。
- [x] Gap 3：`mini_player.dart`、`home_shell.dart`，50.6dp minibar、36dp cover、导航上方无重叠；验证安全区和大字体布局。
- [x] Gap 4：`queue_view.dart`，全屏队列、模式选择、接下来播放计数和队列操作；验证切歌、定位、保存、清空及关闭。
- [x] Gap 5：`profile_view.dart`，资料/听歌报告卡片、账户与设置分组；验证已有登录和个人资料库入口仍可达。
- [x] Gap 6：settings 下新增外观与播放设置页面，复用现有 controller flags 和 settings rows；验证开关更新和持久化。
- [x] Gap 7：实际 `DiscoverView`（`home_view.dart` 未被 HomeShell 使用），按参考排序首页分区，使用已有真实数据；验证加载/空态与内容操作。
- [x] Gap 8：`app_theme.dart` 与手机表面颜色，背景 #1A1A1D、顶栏 #18181B、卡片 #272729、强调 #EC356F；验证主题回归。
- [x] Gap 9：`player_view.dart`，歌词页 31dp 顶栏、65.1dp cover、22.6dp 标题与艺人 chip；验证歌词切换、返回和大字体。
- [x] 最终：格式检查、静态分析、全量 `flutter test`，条件允许时构建并在已授权真机验证；更新交接文档，明确完成项与未验证项。

## 最终结果

- 本轮支持范围的实现完成，checkpoint：ee49912、9d6ca12、dec146a、055396b、3026b95、054e929、5c65d43。
- 2026-12-13 全量 Flutter 测试 873/873，通过；整个 lib/test 静态分析无问题，20 个整合文件格式检查无变化，diff 检查通过。
- Android arm64 debug APK 构建成功，已通过 adb install -r 安装真机。实际首页导航和个人中心尺寸已读 XML/截图；当前手机为浅色主题。尚未完成全屏逐像素验收。
- 完成勾选指现有 API/controller 支持范围。常听艺人新作、个性化推荐、节奏/蓝牙歌词等缺少当前能力的内容已明确标注，未伪造统计或开关；完整缺口写回 handoff。
