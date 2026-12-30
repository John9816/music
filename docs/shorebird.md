# Shorebird 热更新接入说明

代码侧已接入（`shorebird_code_push` 依赖、`lib/core/services/shorebird_service.dart`、
启动检查补丁并提示重启、关于页显示补丁版本）。**账号与 app_id 还没接通**，
`shorebird.yaml` 里是占位 app_id；在接通之前，普通构建不带更新器，
应用内显示「未启用」，一切照常，不会崩。

## 还差的一步（需要 Jack 本人操作）

Shorebird 登录是浏览器 OAuth（Google / GitHub / Microsoft 账号），
Muse 的邮箱 `sankuai@muse.ai` 不是这三家的账号，没法直接注册；
且当前环境没有浏览器可走 OAuth。因此需要 Jack 用自己的 Google 或
GitHub 账号完成一次登录（二选一）：

1. 本机（Mac）装 CLI 并登录、初始化（推荐，app_id 直接写回仓库）：

   ```bash
   curl --proto '=https' --tlsv1.2 https://raw.githubusercontent.com/shorebirdtech/install/main/install.sh -sSf | bash
   shorebird login          # 浏览器 OAuth
   cd music && shorebird init   # 生成真实 app_id 覆盖 shorebird.yaml
   git add shorebird.yaml && git commit -m "chore: shorebird app_id" && git push
   ```

2. 或在任意机器跑 `shorebird login --device`，按提示在手机/电脑浏览器
   输入设备码完成 OAuth，再跑 `shorebird init`。

CI workflow：内容在 `docs/shorebird-workflow.yml`。当前推送凭据没有
GitHub `workflow` scope，推不进 `.github/workflows/`；请 Jack 在网页端
把该文件内容建为 `.github/workflows/shorebird.yml`（Actions 页 New workflow
或直接在仓库里新建文件粘贴），一次即可。

CI 令牌：Shorebird Console → 组织 Settings → Service accounts 建一个
Developer 角色服务账号，生成 API key，存为 GitHub 仓库 secret
`SHOREBIRD_TOKEN`（Settings → Secrets and variables → Actions）。
个人 key（Account → API keys）也能用，但账号删了就失效。

## 发版流程（接通后）

热更新只能改 Dart 代码；原生代码（Kotlin/Swift/插件/图标/权限）变更
必须走正常发版。补丁只对「用 shorebird release 构建的那个版本」生效。

### 正式版（带热更新能力的包）

版本号照常先升（pubspec `version: x.y.z+build`，build 号必须递增），然后：

```bash
shorebird release android --artifact apk   # 产物 APK 照常走现有分发（R2/更新清单）
shorebird release ios                      # iOS 需签名环境；CI 里目前 --no-codesign
```

或 GitHub Actions 手动跑 `Shorebird code push` workflow，选
`action=release`。注意：**只有这个包**能收到后续补丁，之前用
`flutter build` 发的包收不到——所以接通后的第一个正式版就要用
shorebird release 构建并推给用户。

### 热补丁（Dart 小修复，不用重新发包）

改完 Dart 代码、测试通过后，针对已发布版本推补丁（版本号不用升）：

```bash
shorebird patch android --release-version 1.1.78+89
shorebird patch ios --release-version 1.1.78+89
```

或 Actions 手动跑 workflow 选 `action=patch` 并填 release 版本。
用户下次启动时应用自动检查并下载补丁，下载完弹「重启应用后生效」，
重启后即跑新代码；关于页「热更新补丁」行可看当前补丁号，点按可手动检查。

### 回滚

Shorebird Console 里对补丁做 rollback；设备下次检查时会回到
release 原始代码并同样提示重启。

## 本地验证补丁

```bash
shorebird preview android   # 把已发布 release+补丁装到设备上预览
```

## 注意

- `shorebird.yaml` 里 `auto_update: false`：更新由
  `ShorebirdService` 驱动（检查→下载→提示重启），不要改回 true，
  否则会和应用内提示重复下载。
- 补丁不改 app 版本号，现有 APK 自更新逻辑不受影响；两者并存：
  大版本走 APK 更新，小修复走补丁。
- 免费档有补丁/设备额度限制，超额后补丁不再下发（应用无感降级）。
