# Handoff Summary — DuckMusic ↔ TuneFreeNext 1:1 UI 对齐（Session #30）

> 用途：会话交接。新会话开头贴「读 docs/handoff/duckmusic-1to1.md，继续里面的工作」。
> 参考基线文档：docs/superpowers/research/2026-11-07-tunefree-control-alignment.md

## 1. 目标与验收标准（任务目标）
- 目标：让 DuckMusic（Flutter，`lib/`）在布局 / 特效 / 配色 / 控件上 **1:1 照抄**手机里 TuneFreeNext 4.3.9（TFN）的体验。
- 验收：逐屏对照 TFN 真机截图与 DuckMusic 实测，间距 / 尺寸 / 颜色 / 文案 / 语义在容差内一致；`flutter test` 全绿。
- ⚠ 政策边界：允许在真机上观察并对齐**外观与行为**；**不允许**拷贝 TFN 源码 / 资源，也不得声称"逐行克隆代码"。

## 2. 当前状态
- 阶段：**进行中**（会话 #30 未产生任何代码改动，上一轮在动手前被用户中止）。
- 停在：准备开始编辑 `lib/features/player/player_view.dart`（Gap #1 播放页）；所有目标代码已逐行读取确认，无需重读。
- 最后 commit：`c4e90a1` — checkpoint: TFN 1:1 UI 对齐前基线。
- 工作区：干净；仅 `docs/handoff/`（本文件所在目录）未跟踪。历史提交链 `c4e90a1 ← 77235ec ← 9713f10 ← bd2d9ee ← bbcdfb5 ← 37a5858 ← 0da8599`。
- 真机：`adb devices` → `3B66B9021S800000 device`（PYF110 ColorOS，1272×2772px，1dp=3.5px），已连接，无需 fallback 环境。

## 3. 已完成
- [x] TFN 4.3.9 真机参考采集完成：`build/qa/tunefree-1to1-2026-12-12/`（`phone/` 46 个截图+UI dump，`duck/` 对照，`cap.sh`/`parse.py`/`sample.py` 工具）。
- [x] TFN 4.3.9 逐屏尺寸/配色规格已提取（见第 7 节"已知问题/坑"顶部规格表）。
- [x] DuckMusic 播放页 / 导航 / mini player / 队列 / 我的 / 设置 关键控件源码已逐行核对（见第 6 节文件表）。
- [x] 会话 #25 的 UI 改动与测试工具链已固化为基线 commit `c4e90a1`（`flutter test` 全绿 842 通过，~41s）。
- 已排除方案：`view_image`（本机不允许查看截图，改用 XML dump + `sample.py` 取色）；`read` 工具（不可用，改用 `sed -n`）；直接 `sudo xcodebuild -license`（改为 fallback 环境绕过）。

## 4. 未完成 / 下一步（按优先级）
1. **Gap #1 播放页**（`lib/features/player/player_view.dart`，3110 行）：
   - `_PlayerUtilityTray`(L1176)/`_PlayerUtilityAction`(L1195)：Android 3 个 pill → 3 个裸 ~40dp 图标；文案 歌词→显示歌词 / 设备→音频输出 / 队列→播放队列。
   - `_MobileControls`(L1074)：在 transport 行下方、`_PlayerUtilityTray` 上方新增全宽音量 SeekBar（~311dp，复用 `_VolumeBar` 模式，`player.volume`/`setVolume`，语义 `{pct}%, 播放器音量`）。
   - `_MobileProgressRow`：把时间并入 `GProgressBar` 的 semanticLabel（`已播,总时长总时长`）。
   - `_MobilePlayerTopBar`(L955)：高度 48→31dp。`_MobileCoverStage`(L1050)：去掉 Android `maxWidth/1.33` 上限，海报全宽（~363×417dp）。
   - transport 尺寸→上一首 57.7 / 播放 72.6 / 下一首 57.7dp；`_PosterNextLine`(L1295) 可选补 `词：xxx` 署名。
2. **Gap #2 底部导航 4→3 tab**（探索/资料库/我的，121.1dp）：改 `lib/features/home/mobile_navigation.dart`（去"搜索"、widthFactor→.333、对齐→`Alignment(selected-1,0)`）+ `home_shell.dart` 的 `_BottomNav`（~L1720–1830）用 `_tabToPageIndex`；搜索入口移到顶栏 `_focusSearch()`(L264)。
3. **Gap #3 mini player/导航冲突**：`mini_player.dart` 让 minibar 50.6dp 干净地浮在导航上方。
4. **Gap #4 播放队列**：底部 sheet → 全屏；模式 chips、"接下来播放 + N 首"、定位当前/存为歌单/清空 28.9dp、行 52.6dp cover 39.7dp；更新 `showQueueSheet` 调用方。
5. **Gap #5 我的**：编辑资料卡片 + 听歌数据报告卡片 + 账户分组 + 设置分组（`profile_view.dart`）。
6. **Gap #6 新建 外观与显示 + 播放设置 页**（用 SettingsController flags + `settings_components.dart` 的 Section/Group/Row/Switch/`showSettingsPicker`）。
7. **Gap #7 首页分区**（`home_view.dart` 622L 未读）：专属精选/最近播放/此刻想听/精选歌单/常听艺人的新作/新歌速递。
8. **Gap #8 配色**：TFN 背景 #1A1A1D/#18181B、卡片 ~#272729、强调粉 #EC356F（Duck 现 #101113 系 + #FF375F）。
9. **Gap #9 歌词大视图**：bar 31dp + cover 65.1dp + title 22.6dp + 艺人 chip。

## 5. 关键决策与约束
- 决策：先做 Gap #1 播放页（用户最直观、改动集中在一个文件），每完成一个 Gap 提交一次 checkpoint。
- 用户要求：**"直接照抄…1:1 的"**；已授权用 ADB 真机截图对齐；未要求逐行克隆代码。
- 不要改：TFN 的源码 / 资源；不要声称代码级克隆。会话 #30 中止前**无任何代码改动**，动手前先与用户确认是否仍从 Gap #1 开始或有优先级调整。

## 6. 关键文件
| 文件 | 作用 |
| --- | --- |
| `lib/features/player/player_view.dart` | 播放页（3110 行，Gap #1 主战场；控件行号见第 4 节） |
| `lib/features/player/mini_player.dart` | mini player + `_VolumeBar`(L1104) 复用模式 |
| `lib/features/home/mobile_navigation.dart` | 底部导航（171 行，Gap #2 改 3 tab） |
| `lib/features/home/home_shell.dart` | 外壳/页面路由/`_BottomNav`（1918 行） |
| `lib/features/home/home_view.dart` | 首页分区（622 行，Gap #7） |
| `lib/widgets/glass.dart` | GProgressBar/GPressScale/GToolbar 等（2018 行） |
| `lib/features/settings/settings_components.dart` | Section/Group/Row/Switch/showSettingsPicker |
| `lib/features/settings/settings_view.dart` | 现有设置页（无 外观/播放设置，需新建） |
| `lib/features/profile/profile_view.dart` | 我的（Gap #5） |
| `lib/core/theme/app_theme.dart` | 主题/配色（Gap #8，611 行） |
| `lib/widgets/playback_mode_button.dart` | 播放模式按钮 |
| `build/qa/tunefree-1to1-2026-12-12/` | TFN 参考采集 + cap.sh/parse.py/sample.py |

## 7. 已知问题 / 坑
- **TFN 4.3.9 关键规格（px@1272×2772；dp=px÷3.5）**：
  - 播放页：bar 31dp；海报 ~363×417dp 全宽（点击→歌词）；"下一句" 33×15dp + "词：xxx" 署名；喜欢/更多 39.7dp 圆 white.14；SeekBar 311×54dp（时间在 desc 内）；transport 上一首 57.7/播放 72.6/下一首 57.7dp；音量 SeekBar 311×38dp（transport 与底部图标之间，语义 `{pct}%, 播放器音量`）；底部 3 裸图标 显示歌词/音频输出/播放队列 40×39.7dp，中心 x=109.4/181.7/254dp。
  - 导航：3 tab 121.1dp；mini player 50.6dp，cover 36dp。
  - 队列：全屏；行 52.6dp cover 39.7dp；模式/操作图标 28.9–39.7dp。
- **颜色原始采样**：TFN 顶栏 #18181B、背景 #1A1A1D、强调 #EC356F、minibar #391F26、navbar #221D20；Duck 顶栏 #0E1115、背景 #101317；Duck tokens bg #101113、surface #111113、surfaceRaised #1B1D21、surfaceHigh #2C2C2E、brand 绿 #2FD365、律动红 #FF375F。
- **环境限制**：
  - `view_image` 不可用 → 用 XML dump（`parse.py`）+ `sample.py` 取色；`read` 工具不可用 → 用 `sed -n 'A,Bp' file`。
  - git/flutter 需 fallback 环境（Xcode license 未接受）：`export PATH="/Users/wangweijie/.cache/codex-runtimes/codex-primary-runtime/dependencies/bin/fallback:$PATH"` + `export DEVELOPER_DIR=/Library/Developer/CommandLineTools`；**adb 不需要** fallback。
  - `python3` shim 坏 → 用 `~/.pyenv/versions/3.13.14/bin/python3`；macOS grep 无 `-P`；`exec` 偶发 `unsupported call: exec` → 重试。

## 8. 环境与验证
- 测试（基线 All tests passed! +842，~41s）：
  ```
  export PATH="/Users/wangweijie/.cache/codex-runtimes/codex-primary-runtime/dependencies/bin/fallback:$PATH"
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
  cd /Users/wangweijie/projects/xcode/DuckMusic && /Users/wangweijie/development/flutter/bin/flutter test
  ```
- 真机启动：TFN `am start -n com.sayqz.tunefreenext.app/.MainActivity`；DuckMusic `monkey -p com.music.player.debug -c android.intent.category.LAUNCHER 1`。dump：`adb -s 3B66B9021S800000 shell uiautomator dump /sdcard/d.xml && ... cat`；唤醒 `input keyevent KEYCODE_WAKEUP`；tap 后 sleep ≥3s。
- 导航坐标：DuckMusic 探索[196,2604] 搜索[489,2604] 资料库[783,2604] 我的[1076,2604]；TFN 探索[212,2637] 资料库[636,2637] 我的[1060,2637]。

## 9. 给新会话的第一条消息
> 读 docs/handoff/duckmusic-1to1.md，从第 4 节"下一步"开始。先确认用户是否仍从 Gap #1（播放页）开始；所有播放页目标代码已逐行读取，无需重读。
