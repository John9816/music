# Handoff — DuckMusic ↔ TuneFreeNext 手机界面对齐

> 更新：2026-12-16。继续工作时先读第 4 节“下一步”，不要重做已提交项。
> 参考基线：`docs/superpowers/research/2026-11-07-tunefree-control-alignment.md`。
> 本轮计划：`docs/superpowers/plans/2026-12-13-tunefree-1to1-continuation.md`。

## 1. 目标和边界

按已采集的 TuneFreeNext 4.3.9 手机外观和行为对齐 DuckMusic Flutter 页面；使用现有真实数据和控制器能力。可以观察外观、交互和尺寸，不复制第三方源码或资源。

本轮已完成现有能力范围的界面改动，全量测试通过并安装开发版。**尚不能声称所有交互或逐像素完整 1:1**：部分参考能力缺少当前接口，完整真机逐屏视觉验收还未完成。

## 2. 当前状态

- 分支：`flutter-migration`。本轮实际起点是 `3b22c4a`，并非旧交接里的 `c4e90a1`。
- 最新代码 checkpoint：`5c65d43`。
- 全量 `flutter test --no-pub`：**873/873 passed**（2026-12-13，约39秒，日志 `/private/tmp/duck-full-tests-verified.log`）。
- 整个 `lib` / `test` 静态分析：`No issues found!`；20 个整合文件格式检查无变化；`git diff --check` 通过。
- Android arm64 debug APK 构建成功：`build/app/outputs/flutter-apk/app-debug.apk`；`adb install -r` 已成功更新真机开发版 `com.music.player.debug`。没有发布 Release、改版本或清除用户数据。
- 已授权真机 `3B66B9021S800000` 已连接：1272×2772px，560dpi，即3.5px/dp。此次采集时手机为浅色/跟随系统设置，保留原偏好。
- 用户原有未跟踪 `docs/handoff/TEMPLATE.md` 未改动，不要误提交。

## 3. 已完成：不要重复

| 项目 | 最终行为 | checkpoint |
| --- | --- | --- |
| Gap 1 播放页 | Android 31dp顶栏、57.7/72.6/57.7dp transport、38dp音量Slider、三个40dp裸工具图标、进度时间语义；音量失败消息按最新更新合并 | `ee49912` |
| Gap 2 / 3 导航与mini player | 探索/资料库/我的三tab，顶栏搜索进入原搜索页；50.6dp integrated minibar、36dp封面，只有播放/下一首按钮，位于45.1dp导航上方；安全区/横屏/大字体适配 | `3026b95` |
| Gap 4 队列 | Android全屏，其他平台保留原draggable sheet；真实选歌/定位/模式/保存整个队列/确认清空；52.6dp行与39.7dp封面；零动画直接定位，保存检查token和sessionGeneration | `dec146a` |
| Gap 5 / 6 我的与设置 | 编辑资料、真实报告入口、账户/设置分组；独立外观与显示/播放设置页，现有开关持久化与音源独立音质，保留会员会话保护和资料库入口 | `9d6ca12` |
| Gap 7 首页 | **实际使用的 DiscoverView**按专属精选→最近播放→此刻想听→精选歌单→常听艺人的新作→新歌速递排序；真实历史、推荐歌单与歌曲，缓存/空态/独立重试；历史检查同token新会话 | `054e929` |
| Gap 8 配色 | 深色背景#1A1A1D、顶栏#18181B、卡片#272729、默认粉#EC356F、minibar#391F26、navbar#221D20；标准Android暗色chrome为实色，保留其他已存强调色与固定品牌绿 | `054e929` / `3026b95` |
| Gap 9 歌词 | Android 31dp返回区域、65.1dp封面、22.6dp标题及歌手chip；封面/返回按钮恢复封面页，歌词状态保留；横屏与2倍字体可用 | `055396b` |
| 整合修复 | 浅色队列艺人/计数字体、淡色强调选中标题满足4.5对比度；旧视觉fixture按真实全屏背景/新路由更新，保留像素、可读性和交互断言 | `5c65d43` |
| 2026-12-16 视觉深化（待宿主机验证提交） | 搜索页对齐 `06-search`（单行圆角搜索框+返回/漫游+独立胶囊音源选择器+14类2列渐变「分类浏览」直通 `PlaylistsView(initialCategory:)`）；播放页新增半透明波形音质胶囊、自绘引号歌词气泡与同心圆音频输出图标、歌词页顶部居中抓手+无灰底歌手名+右下角 `AA \| 皮肤` 悬浮胶囊、内嵌队列圆形半透明操作按钮；探索顶栏白色声波图标直通漫游与此刻想听卡片对齐 `08-songmenu`；个人中心升级 `VIP` 字标与真实 `NotificationApi` 未读红点角标；`Song.fromUserLibraryItem` 补全历史封面多字段解析 | 未提交工作区 |

定向证据：播放器98项、个人中心/设置36项、首页/主题46项、最终视觉/overlay/sticky fixture51项通过；均已进行独立复查。最终以873项全量通过为准。

原采集 `build/qa/tunefree-1to1-2026-12-12/phone/` 没有重做。新开发版有限真机证据在 `build/qa/tunefree-1to1-2026-12-13/duck/`：

- `01-home.xml`：确认三tab各121.1dp、45.1dp导航和搜索入口。
- `03-current.xml/png`：实际浅色个人中心，编辑资料卡104dp、报告78dp、账户行约45dp。
- `02-player.png`：播放器当时沿用用户原皮肤，仅作为观察记录，没有对应同步XML，不用于量尺或完整像素验收。采集中前台切到其他应用的一份XML已丢弃。

## 4. 下一步：只做尚未完成的部分

1. **补完整逐屏视觉验收**：用现有参考对照新版首页、经典/海报播放页、歌词、全屏队列、我的、外观/播放设置。在可稳定操作真机时检查深色与浅色，不把当前用户皮肤或实时数据差异当作参考尺寸。当前真机截图只验证了有限布局；dark颜色有widget绘制测试，尚无本轮稳定真机逐点采色。
2. **解决真实能力缺口**，需先确认可用后端/原生能力再实现，不能新增假开关或样例统计：
   - 常听艺人新作没有接口，页面明确显示暂时无法获取。当前 `getDailyRecommend` 实际调用匿名 `/api/v1/music/new`，不是个性化推荐；推荐歌单也为匿名推荐。
   - 邀请奖励、“我的分享”列表没有已实现接口；参考节奏响应、与其他应用同时播放、常亮、TTML优先、蓝牙歌词、资料库分类排序、歌单同步/插入位置缺少控制器/runtime能力。本轮明确停用或省略，未冒充其他功能。
3. **已有报告页的错误状态**：`lib/features/settings/listening_ranking_view.dart` 的个人时长请求失败仍回退零值，是原有逻辑，本轮只复用入口。若继续完善报告，先补真实失败与会话保护测试，再取消伪零值回退。个人中心卡片没有制造歌曲数/时长。
4. **推荐歌单多页细化验证**：当前加载器按真实source/string detail ID分页，已复查推进与终止；现有新增测试只覆盖单页，后续补多页与中途失败证据。

以上是继续项，不要重新实现已提交Gap 1–9的支持范围，也不要再要求用户确认是否从Gap 1开始。用户已经授权直接继续、ADB验证与checkpoint。

## 5. 关键文件与决定

- `lib/features/home/home_shell.dart` 当前首页是 **DiscoverView**；`home_view.dart` 未用于这个首页，不能只改死代码。
- `lib/features/discover/discover_view.dart`：Android <840dp包含横屏的新首页分区；iOS/桌面沿用原hero/专辑/每日推荐结构。
- `lib/features/player/player_view.dart`：手机播放器与歌词信息头部；`queue_view.dart`：Android全屏队列；`mini_player.dart`：integrated与非integrated路径。
- `lib/features/profile/profile_view.dart` 与 `lib/features/settings/{settings_view,appearance_settings_view,playback_settings_view}.dart`：个人中心与设置路由。
- `lib/core/theme/{app_theme,design_tokens}.dart`、`lib/widgets/{music_glass_surface,system_chrome,glass}.dart`：深色表面/共享chrome。
- `SettingsController` 本轮只改默认accent及缺省回退为rhythmRed，没有扩展不支持的flags。
- 三tab主页面映射使用 `_tabToPageIndex`，搜索仍是保留状态的原页面，由探索顶栏 `_focusSearch()` 进入。

## 6. 参考规格和工具坑

- 参考播放页正确文件是 `phone/01-player.xml`；`09-player2.xml` 实际是探索页。
- 参考播放页：bar31dp；海报约363×417dp；transport57.7/72.6/57.7dp；音量311×38dp；三个工具图标40dp，中心x=109.4/181.7/254dp。歌词header：bar31、cover65.1、title22.6dp。
- mini player50.6dp，cover36dp；导航每tab121.1dp，导航条45.1dp。队列行52.6dp，cover39.7dp。
- 原始暗色：顶栏#18181B、背景#1A1A1D、卡片#272729、强调#EC356F、minibar#391F26、navbar#221D20。
- XML解析/取色复用原目录 `parse.py` / `sample.py`，Python使用 `/Users/wangweijie/.pyenv/versions/3.13.14/bin/python3`。
- 播放状态存在持续动画时不要无限 `pumpAndSettle`；暂停或bounded pump。seman­tics handle用try/finally dispose。
- 手机设置子页已重组；旧测试不能再要求所有开关直接出现在SettingsView。Android队列也不能再断言BottomSheet/DraggableScrollableSheet。

## 7. 环境与复验命令

Flutter缓存在工作区之外，需正规工具授权；git/Xcode采用fallback环境。**PATH还要包含Flutter bin**，否则打包测试的shell子进程找不到dart。

```sh
env PATH=/Users/wangweijie/development/flutter/bin:/Users/wangweijie/.cache/codex-runtimes/codex-primary-runtime/dependencies/bin/fallback:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin DEVELOPER_DIR=/Library/Developer/CommandLineTools /Users/wangweijie/development/flutter/bin/flutter test --no-pub --reporter expanded
```

构建验证（不发布）：同一env前缀后执行 `flutter build apk --debug --no-pub --target-platform android-arm64`。构建日志 `/private/tmp/duck-1to1-apk-build.log`。

静态分析：`/Users/wangweijie/development/flutter/bin/cache/dart-sdk/bin/dart analyze lib test`。

ADB：`adb -s 3B66B9021S800000 ...`。当前开发包 `com.music.player.debug`；不要清用户数据。采集时先确认XML package确为此包，截图与XML尽量同一次执行，前台变化的证据不能混用。
