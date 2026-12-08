# Deployment Browser

**Deployment Browser** 是一个开源的 **Flutter 跨平台桌面 + 移动应用**，用于在 **多标签工作区** 中集中管理 **Jenkins 发版**：浏览项目树、配置分支与构建参数、一键触发构建，并 **实时** 展示队列状态、阶段进度（Pipeline Stage View）与控制台日志。

**作者 & 维护者：** **Guo's**

**仓库：** [github.com/iGuos/Deployment-Browser](https://github.com/iGuos/Deployment-Browser)

![License](https://img.shields.io/badge/license-MIT-blue.svg)
![Platforms](https://img.shields.io/badge/platforms-macOS%20%C2%B7%20Windows%20%C2%B7%20Linux%20%C2%B7%20iOS%20%C2%B7%20Android-555)
![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?logo=flutter&logoColor=white)

文档为简体中文；应用界面支持 **简体中文 / English** 切换。

> 解决 Jenkins Web 页面发版繁琐的痛点：在多标签工作区里集中管理项目，一次性配好分支与参数，一键 Build Now，实时看进度与日志；一套代码同时跑 macOS / Windows / Linux 桌面与 iOS / Android 移动端。
>
> UI 风格借鉴 IDE 多标签 + 深色为主、浅色可选的设计语言。

---

## 截图

> 以下截图均为**演示数据**（本地 mock，见 [tool/demo/](tool/demo/)），不含任何真实 Jenkins 信息。

<p align="center">
  <img src="docs/images/app-desktop.png" alt="Deployment Browser — 桌面主界面：项目树 + 参数表单 + 发版进度" width="820" />
</p>

<p align="center"><em>桌面主界面：顶部多账号标签栏，左侧项目树，中间分支选择与参数表单，右侧实时发版进度（Pipeline 阶段图标：Checkout / Build 已完成、Unit Test 进行中）与控制台日志。</em></p>

<p align="center">
  <img src="docs/images/app-mobile.png" alt="Deployment Browser — 移动端发版与进度" width="300" />
</p>

<p align="center"><em>移动端（窄屏布局）：AppBar + 分支/参数表单 + 实时进度与日志，底部 BottomNav 在项目 / 构建 / 账户间切换。</em></p>

<p align="center">
  <img src="docs/images/app-settings.png" alt="Deployment Browser — Jenkins 配置与设置" width="820" />
</p>

<p align="center"><em>设置页：Jenkins 地址 / 鉴权方式（Token / 密码）配置、测试连接、主题与语言、内置网络代理入口。</em></p>

<p align="center">
  <img src="docs/images/app-stage-cards.png" alt="Deployment Browser — Pipeline 阶段横向卡片视图 + 自定义强调色" width="820" />
</p>

<p align="center"><em>Pipeline 阶段「横向卡片流程图」视图（Checkout → Build → Unit Test → … 用箭头连接）+ 自定义主题强调色（此处为紫色）。</em></p>

---

## 界面布局

**桌面（≥ 1100px）**

```text
┌─────────────────────────────────────────────────────────────┐
│ 应用标题栏 · 主题切换                                          │
├─────────────────────────────────────────────────────────────┤
│ [order-service] [Jenkins 配置] [+]          ← chrome 标签栏    │
├──────────┬──────────────────────────────────────────────────┤
│  项目树   │  ┌──────────────┐ ┌─────────────────────────┐    │
│          │  │ 分支选择器     │ │  发版进度面板             │    │
│ ● 后端组  │  │ 参数表单       │ │  ▓▓▓▓░░  Build #128      │    │
│ ● 前端组  │  │ [立即构建]     │ │  ✓ Checkout              │    │
│          │  └──────────────┘ │  ◐ Test (running)        │    │
│          │                   │  ○ Deploy                │    │
│          │                   ├─────────────────────────┤    │
│          │                   │  实时日志（progressiveText）│    │
├──────────┴──────────────────────────────────────────────────┤
│ 状态栏：● 已连接 jenkins.example.com · 3 tabs                  │
└─────────────────────────────────────────────────────────────┘
```

**移动（< 720px）** — AppBar + 表单 + 进度 + BottomNav（项目 / 构建 / 账户）三段式响应式布局。

---

## 核心特性

- **多账号 Jenkins 配置**：URL + 用户名 + Token / 密码二选一；测试连接；凭证以 **本地 AES-GCM 加密**后存储（不依赖系统钥匙串）。支持多实例并存、命名切换。
- **账号导入导出 / 二维码分享**：批量导出账号 JSON 备份或迁移；通过二维码（`qr_flutter` 生成、`mobile_scanner` 扫描）在设备间快速分享账号。
- **多标签工作区**：Chrome 风格 tab；首页 / 设置 / 项目页可同时打开；状态自动持久化（`shared_preferences`）。
- **项目树**：递归展示 Folder / MultiBranch / Job；按颜色显示最近构建结果；支持搜索过滤与收藏。
- **快速发版**：多分支流水线 → 选择分支；参数化项目 → 动态生成表单；一键 Build Now，并可 **取消运行中的构建**。支持把常用分支设为「默认分支」。
- **历史发版记录**：按 Job 查看最近构建的参数快照、发版人、Git 提交，便于回溯与复刻发版。
- **实时进度与日志**：队列等待、构建进度（基于阶段的进度估算）、Pipeline Stage View 阶段图标（成功 / 失败 / 进行中）；阶段支持 **纵向列表 / 横向卡片流程图** 两种视图切换；`progressiveText` 增量拉取日志，自动滚动，error / warn 关键字着色。
- **构建结束通知**：构建成功 / 失败时弹本地系统通知（桌面 macOS·Linux + 移动 iOS·Android，App 前台运行时；Windows 暂不支持）。可在设置里开关。
- **内置网络代理与 HTTPS 解密**：转发代理 + 加密代理链路；动态生成 MITM 根证书用于调试 Jenkins HTTPS；移动端证书信任探测与安装引导。详见 [docs/NETWORK_PROXY_PLUGIN.md](docs/NETWORK_PROXY_PLUGIN.md)。
- **无 GUI 部署（Linux 服务器）**：`deployment-server` 常驻提供 MCP 接口，`deployment-cli` 像 redis-cli 一样连上去管理账号、令牌和监听端口；可一条命令注册开机自启动。见下文「无 GUI 部署」。
- **主题与国际化**：深色 / 浅色 / 跟随系统三档切换；简体中文 / English（`flutter_localizations` + `intl` + ARB）。
- **响应式布局**：≥ 1100px 桌面侧边栏 + 标签栏；< 720px 移动 BottomNav。
- **技术栈**：**Flutter 3.41** + **Dart 3.11** + **Riverpod 3**（状态管理）+ **dio** + **dio_cookie_manager / cookie_jar**（CSRF 会话）+ **window_manager / desktop_multi_window**（桌面多窗口）。标签/页面切换用轻量 Tab 状态机管理（非 go_router）。

---

## 环境要求

- **Flutter** ≥ 3.41（stable），**Dart** ≥ 3.11
- 各目标平台额外要求：

  | 平台 | 额外要求 |
  |------|----------|
  | macOS 桌面 | Xcode + CocoaPods |
  | iOS | Xcode + CocoaPods + Apple Developer 证书 |
  | Android | Android Studio + 相应 SDK |
  | Windows | Visual Studio + C++ workload |
  | Linux | clang / cmake / ninja-build / pkg-config / GTK |

先用 `flutter doctor -v` 确认本机至少满足 macOS desktop / Chrome 即可开始。

---

## 快速开始

```bash
git clone https://github.com/iGuos/Deployment-Browser.git
cd Deployment-Browser
flutter pub get
flutter gen-l10n
```

运行（Web 最快）：

```bash
flutter run -d chrome          # Web
flutter run -d macos           # macOS 桌面
flutter run                    # iOS / Android（连接设备 / 模拟器后）
```

静态检查与测试：

```bash
flutter analyze
flutter test
pnpm verify                    # 一键验收：flutter test + dart analyze
```

更多架构说明、Jenkins 对接经验（CSRF、Cookie、Pipeline `json=` 触发等）见 **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**。

---

## Jenkins 凭证

应用以 Basic Auth 形式发送，支持两种鉴权方式：

1. **API Token（推荐）**：Jenkins → 右上角用户名 → **Configure** → **API Token** → 添加新 Token，复制到本应用「凭证」字段。
2. **用户名 + 密码**：直接使用 Jenkins 登录密码（未启用二步验证时）。

> 凭证经 **本地 AES-GCM-256 加密**后保存在本机（密文 + 随机主密钥都存于本地，见 `lib/core/storage/encrypted_secret_store.dart`），不使用系统钥匙串,也不会上传任何远程服务。

---

## 内置网络代理与 HTTPS 解密

应用内置转发代理用于移动端或远端设备访问 Jenkins，支持 **加密代理**（代理协议外层 TLS）与 **HTTPS 解密抓包**（服务端动态生成 MITM 根证书与站点证书）。证书与缓存默认保存在本机用户目录：

- macOS：`~/Library/Application Support/Deployment/mitm`
- 其他桌面环境：`~/.deployment/mitm`

这些文件包含私钥和本机根证书，**不能提交到仓库**。开启 HTTPS 解密后，移动端每 15 秒探测代理状态与 MITM 证书信任状态；需信任而未信任时会弹框引导，并打开 `https://<proxy-host>:<proxy-port>/__proxy/cert` 安装页（iOS 需手动安装描述文件并在「证书信任设置」中开启完全信任）。完整说明见 [docs/NETWORK_PROXY_PLUGIN.md](docs/NETWORK_PROXY_PLUGIN.md)。

---

## 无 GUI 部署（Linux 服务器）

没有图形界面的服务器上，用两个命令行程序代替桌面 App，供 Agent 通过 MCP 发版：

- `deployment-server`：常驻服务，提供 MCP 接口（与桌面端同一套工具和令牌规则），并在本机开一个管理 socket；
- `deployment-cli`：连上管理 socket 输入指令，管理 Jenkins 账号、MCP 令牌和监听设置，改动立即生效，不用重启服务。

**1. 构建并上传**（在开发机上执行，产物是单个可执行文件，服务器无需安装 Flutter / Dart）

```bash
pnpm dist:cli:linux          # x86_64 → build/cli/linux-x64/
pnpm dist:cli:linux-arm64    # ARM64  → build/cli/linux-arm64/
scp build/cli/linux-x64/deployment-* user@server:/tmp/
ssh user@server 'sudo install -m 755 /tmp/deployment-server /tmp/deployment-cli /usr/local/bin/'
```

**2. 启动并设为开机自启动**

```bash
sudo deployment-server service install     # 以执行 sudo 的用户身份运行；异常退出 5 秒后自动重启
deployment-server service status           # 查看状态；日志：journalctl -u deployment-browser -f
sudo deployment-server service uninstall   # 取消（配置保留）
```

不用 systemd 时，直接在前台运行 `deployment-server` 即可。

**3. 用 deployment-cli 配置**（以运行服务的用户身份执行；不带参数进入交互模式，带指令则执行一条后退出）

```text
$ deployment-cli
deployment> account add prod --url https://jenkins.example.com --user alice
API Token：                                   ← 隐藏输入，先测试连接，通过才保存
deployment> account import ~/accounts.export   ← 也可导入桌面端「批量导出」的文件
deployment> account projects prod             ← 列出该账号下的全部 Jenkins 项目
deployment> token add agent-a                  ← 进入勾选：先勾账号，再勾项目（不勾 = 全部）；令牌只显示一次
deployment> token edit <id>                    ← 修改备注和范围，当前范围已预先勾上，令牌内容不变
deployment> mcp set port 8765
deployment> mcp set listen all                 ← 默认只监听本机
deployment> mcp enable
deployment> status
deployment> help
```

勾选界面：↑↓ 移动，空格 勾选 / 取消，a 全选 / 全不选，回车 确认，Esc 取消。

脚本里单条执行：`deployment-cli account list`；凭证从标准输入读：`echo "$TOKEN" | deployment-cli account add prod --url ... --user alice`；令牌范围用选项指定：`deployment-cli token add agent-a --accounts prod --projects backend/order-service`（`*` 表示全部）。

**4. Agent 接入**：`POST http://<服务器>:<端口>/mcp`，请求头 `Authorization: Bearer <令牌>`。

**配置与安全**

- 配置在 `~/.config/deployment-browser/`（目录 0700，`config.json` 0600），环境变量 `DEPLOYMENT_CONFIG_DIR` 可改；凭证与桌面端一样 AES-GCM 本地加密，迁移或备份时整个目录一起拷。
- 管理 socket 只在本机、仅运行服务的用户（和 root）能连，不需要另配管理密码；远程管理请先 ssh 上服务器。
- `mcp set listen all` 后 MCP 走明文 HTTP，跨公网使用请加 TLS 反向代理或走 ssh 隧道。
- 服务端暂不支持 Windows；开机自启动仅支持 systemd。

---

## API 一览

| 用途 | 端点 |
|------|------|
| 测试连接 | `GET /api/json` |
| 节点树 | `GET /api/json?tree=jobs[name,url,_class,...{deeper}]` |
| 项目详情 | `GET /job/{path}/api/json`（解析 `actions[].parameterDefinitions`） |
| 触发构建 | `POST .../buildWithParameters`；Pipeline 常见 fallback：`POST .../build` + 表单字段 `json=`（见开发文档） |
| 取消构建 | `POST /job/{path}/{n}/stop` |
| 队列状态 | `GET /queue/item/{id}/api/json` |
| 构建详情 | `GET /job/{path}/{n}/api/json` |
| 控制台日志 | `GET /job/{path}/{n}/logText/progressiveText?start={N}` |
| Pipeline 阶段 | `GET /job/{path}/{n}/wfapi/describe` |

> `{path}` 自动按 `/job/<seg>` 编码以处理 Folder；多分支流水线下 `分支 = 子 job`，实际触发路径为 `parent/branch`。

---

## 项目结构

```text
lib/
├── main.dart                    # 入口（窗口初始化、ProviderScope）
├── app.dart                     # MaterialApp + 主题
├── core/                        # 跨功能基础设施
│   ├── theme/                   # AppColors + AppTheme + ThemeController
│   ├── responsive/              # 桌面 / 移动断点
│   ├── http/                    # JenkinsHttpClient（Basic Auth + 拦截器 + 代理适配）
│   ├── storage/                 # KeyValueStore（SharedPreferences / JSON 文件）+ 本地加密凭证
│   ├── locale/                  # 语言控制器
│   └── utils/                   # logger / 时长格式化 / 错误日志
├── features/
│   ├── settings/                # Jenkins 配置、多账号、导入导出、二维码分享、代理设置
│   ├── workspace/               # 多标签工作区（home / sidebar / tab bar / status bar）
│   ├── jenkins/                 # Jenkins API + 项目页 + 参数表单 + 项目树
│   └── release/                 # 发版流程（trigger / progress / log）
├── plug/
│   ├── network_proxy/           # 内置 HTTP/HTTPS 代理、MITM 证书、代理状态探测
│   └── mcp_server/              # 内嵌 MCP 接口（供 Agent 发版）
├── headless/                    # 无 GUI 服务端 / 管理端（纯 Dart，不依赖 Flutter）
└── l10n/                        # 国际化（zh / en）
bin/
├── deployment_server.dart       # 无 GUI 服务端入口
└── deployment_cli.dart          # 管理端入口
```

---

## 脚本

| 脚本 | 说明 |
|------|------|
| `pnpm dev` | `flutter run -d macos` |
| `pnpm dev:web` | `flutter run -d chrome --web-port=5173` |
| `pnpm analyze` | `flutter analyze` 静态检查 |
| `pnpm test` | `flutter test` 单元 / Widget 测试 |
| `pnpm verify` | `flutter test && dart analyze` 一键验收 |
| `pnpm dist:macos` | 构建 macOS app |
| `pnpm dist:macos:dmg` | 构建 macOS app 并打包 DMG（`scripts/build-macos-dmg.py`） |
| `pnpm dist:windows` | 构建 Windows |
| `pnpm dist:web` | 构建 Web |
| `pnpm dist:ios` | 构建 iOS IPA |
| `pnpm dist:android` | 构建 Android APK |
| `pnpm dist:cli` | 构建本机的 `deployment-server` / `deployment-cli` |
| `pnpm dist:cli:linux` | 交叉编译 Linux x86_64 版（`build/cli/linux-x64/`） |
| `pnpm dist:cli:linux-arm64` | 交叉编译 Linux ARM64 版（`build/cli/linux-arm64/`） |
| `pnpm clean` | `flutter clean` |

构建产物路径：

```bash
flutter build macos      # → build/macos/Build/Products/Release/deployment.app
flutter build windows    # → build/windows/runner/Release/
flutter build linux      # → build/linux/x64/release/bundle/
flutter build apk        # → build/app/outputs/flutter-apk/app-release.apk
flutter build ipa        # → build/ios/ipa/*.ipa
flutter build web        # → build/web/
```

---

## 安全说明

- 凭证以 **AES-GCM-256 本地加密**存储(`EncryptedSecretStore`),不上传任何远程服务;不再使用系统钥匙串。
  > 注:主密钥与密文同存本机,属**本地加密**——可防止配置被明文直接读取,但无法抵御能完整访问本机文件的攻击者。需要更强保护可改为「用户主密码派生密钥」。
- MITM 根证书与私钥保存在本机用户目录，且不纳入版本控制；重新生成根证书后旧站点证书缓存自动失效并重建。
- Basic Auth 凭证在请求时即时注入，不持久化到日志或缓存。

---

## 路线图 / TODO

- [x] 桌面端原生通知（构建完成 / 失败）
- [x] 自定义状态栏快捷指标 / 主题色自定义
- [x] Pipeline 阶段横向卡片流程图视图
- [ ] 移动端**离线**推送（App 关闭时也能收到；需独立服务端监听 Jenkins + FCM/APNs，当前仅支持前台运行时的本地通知）
- [ ] GitHub Actions 自动出 Release 包

---

## 截图复现（演示数据）

上方截图全部来自本地 mock，不依赖真实 Jenkins。复现方式：

```bash
# 1. 启动 mock Jenkins（零依赖，返回演示项目树 / 参数 / 进行中的构建 / 日志）
python3 tool/demo/mock_jenkins.py 8732

# 2. 以演示入口运行（自动注入演示账号、打开项目页并触发一次构建）
flutter run -d macos -t tool/demo/demo_main.dart \
  --dart-define=DEMO_PORT=8732 --dart-define=DEMO_SCREEN=project \
  --dart-define=DEMO_W=1380 --dart-define=DEMO_H=880
```

`DEMO_SCREEN=settings` 可直接打开设置页；`DEMO_W` / `DEMO_H` 调小到 < 720 宽即进入移动端布局。演示入口用内存版 `SharedPreferences` 注入数据，**不读写真实钥匙串或用户数据**。

---

## License

本项目以 **MIT License** 开源，详见 [LICENSE](LICENSE)。Copyright © 2026 Guo's。
