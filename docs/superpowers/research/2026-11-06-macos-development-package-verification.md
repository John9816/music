# macOS 1.1.46 开发包复核

日期：2026-11-06（Asia/Shanghai）。仓库提交：`2ab920a`，分支：`flutter-migration`。

按用户要求，本次只验证已有开发包，不重建、不发布。结论：该开发包的应用资源签名有效，包含 helper 后的完整性检查通过，arm64 本机启动通过。原调查中的正式线上 DMG 不在本次验收范围内。

## 验证对象

- 文件：`build/qa/production-readiness/artifacts/DuckMusic-Flutter-v1.1.46-macOS-arm64-development.dmg`
- 版本 / 构建：`1.1.46+57`
- Bundle ID：`com.751152.duckMusic`
- 大小：47,064,596 bytes
- SHA-256：`d5964795ff5958b8751f47c8cd701382575b4a70b17982e0d9ccfa6837ebab8a`
- 签名：`Signature=adhoc`，`TeamIdentifier=not set`

SHA-256 与 2026-09-13 验收记录一致；本次没有修改 DMG 或重新签名。

## 本次实际结果

| 检查 | 结果 |
| --- | --- |
| `hdiutil verify` | exit 0，checksum VALID |
| 只读挂载后 `verify_macos_app.sh … arm64 1.1.46 57 development` | exit 0；版本、构建号、bundle ID、helper 存在性与架构检查通过 |
| 应用内 Mach-O 架构 | 27 个文件均包含 arm64 |
| 应用 `codesign --verify --deep --strict` | valid on disk / satisfies its Designated Requirement |
| helper `codesign --verify --strict` | valid on disk / satisfies its Designated Requirement |
| 从 DMG 复制出的 app 再次验证 | exit 0，同样通过 27 个 Mach-O 与完整签名检查 |
| helper 实际执行 | `audit-unknown-command --json` 返回 `code=unknown`，exit 2，符合协议预期 |
| 原生应用启动 | 显示“继续聆听”登录界面；进程路径确认来自本次诊断副本 |
| Bash / entitlements 静态检查 | 四个发布脚本 `bash -n` 通过，Helper / Release entitlements 均通过 `plutil -lint` |
| 诊断挂载清理 | `hdiutil detach` 成功，后续挂载清单中无本次镜像 |

本次没有复现 `a sealed resource is missing or invalid` 或 `file added: …/duckmusic-ios-helper`。

诊断副本与原始日志保存在 `build/qa/macos-dev-verification-2026-11-06/`：

- `verify-mounted-app.log`：挂载后应用验收。
- `signature.log`：应用签名类型。
- `verify-copy.log`：复制后应用验收。
- `helper.json`、`helper.stderr`：helper 执行结果。
- `native/7511.app`：从本次只读挂载复制并实际启动的应用。

## 自动化测试限制

尝试运行了以下命令：

```sh
CI=true FLUTTER_SUPPRESS_ANALYTICS=true \
DEVELOPER_DIR=/Library/Developer/CommandLineTools \
flutter --no-version-check test --no-pub \
  test/macos_release_packaging_test.dart --reporter expanded
```

命令 exit 1，在 `objective_c-9.5.0/hook/build.dart` 获取 SDK 路径时失败，尚未执行测试用例。hook 的环境变量白名单不传递 `DEVELOPER_DIR`；默认 `xcrun --show-sdk-path --sdk macosx` 报 Xcode 许可尚未接受。单独指定 Command Line Tools 的架构、签名和现有产物验证不受影响。本次没有接受许可或修改全局 Xcode 选择，也不将历史 16 项测试结果记为本次通过。

开发包签名与启动验收已完成；Developer ID、Apple 公证、Gatekeeper 正式分发验收不属于此次范围。未改变版本、提交或推送代码、上传产物、替换线上资产或覆盖 `/Applications` 安装；未进行登录或业务操作。
