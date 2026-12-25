# MenuGrove

[![下载 macOS 通用版 DMG](https://img.shields.io/badge/下载_MenuGrove-DMG-137C68?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ElvesYuki/menugrove/releases/latest/download/MenuGrove.dmg)
[![最新版本](https://img.shields.io/github/v/release/ElvesYuki/menugrove?label=Release)](https://github.com/ElvesYuki/menugrove/releases/latest)
![macOS 15 及以上](https://img.shields.io/badge/macOS-15%2B-30363d)
![支持 Apple Silicon 和 Intel](https://img.shields.io/badge/Apple_Silicon_%2B_Intel-Universal-30363d)

[下载安装](#下载安装) · [应用内更新](#应用内更新) · [首次打开与常见问题](#首次打开与常见问题) · [配置 Codex](#用-menugrove-启动-codex) · [观看 9 秒演示](docs/media/demo.mp4) · [从源码构建](#从源码构建)

> 当前安装包采用临时签名，未使用 Apple Developer ID 签名，也未经过 Apple 公证。首次打开前请阅读下方安全提示。

**为解决 Mac 上 Codex 反复重连而做的菜单栏工具。无需改动 Codex，点一下就能带着代理设置启动原应用。**

如果从 Dock 打开 Codex 后经常看到「正在重连」，但在终端里设置代理环境变量再启动就能稳定连接，MenuGrove 可以帮你省掉每次手动敲命令的步骤。

- **对原应用无侵入。** MenuGrove 通过 macOS 原生接口打开你已安装的 `Codex.app`，只在启动时传入代理环境变量。无需修改应用文件、重新签名或更改系统代理。
- **打开后照常使用。** 从 MenuGrove 菜单栏面板点一下 Codex，你会看到熟悉的 Codex 界面，Dock 里也保留原来的应用图标。之后可以照常用 Dock 或 ⌘Tab 切换。
- **MenuGrove 在后台常驻。** 它只在菜单栏显示系统指标，不占用 Dock 位置。启动成功后面板自动收起，退出 MenuGrove 也不会关闭已经打开的 Codex。

[![MenuGrove 菜单栏面板，显示代理端口、实时系统指标和应用列表。图中以 ChatGPT 为例。](docs/media/panel.png)](docs/media/demo.mp4)

## 下载安装

支持 **macOS 15 或更高版本**。Apple Silicon 和 Intel Mac 共用同一个安装包，不需要安装 Xcode。

1. 下载 [MenuGrove.dmg](https://github.com/ElvesYuki/menugrove/releases/latest/download/MenuGrove.dmg)。在 [Releases](https://github.com/ElvesYuki/menugrove/releases/latest) 页面手动下载时，选择 Assets 中的 DMG。`Source code` 是给开发者的源码。
2. 打开磁盘映像，把 **MenuGrove** 拖到 **Applications（应用程序）**。更新前先从 MenuGrove 面板右上角退出旧版，再替换原位置的应用，避免保留两个副本。
3. 推出磁盘映像，从「应用程序」打开 MenuGrove。在屏幕顶部点击 CPU、内存和网速数字即可展开面板。

<img src="docs/media/install.png" alt="打开安装盘，把 MenuGrove.app 拖入 Applications 文件夹" width="530">

<details>
<summary>校验下载的 DMG（SHA-256）</summary>

将[校验文件](https://github.com/ElvesYuki/menugrove/releases/latest/download/MenuGrove.dmg.sha256)与同一版本的 DMG 保存在「下载」目录，保留原文件名。在终端执行以下命令。

```sh
cd ~/Downloads
shasum -a 256 -c MenuGrove.dmg.sha256
```

出现 `MenuGrove.dmg: OK` 说明文件与该版本的校验值一致。校验和不能替代开发者签名和公证。

</details>

### 应用内更新

**从 v0.1.0 升级** 请先退出旧版，下载上方 DMG，替换原位置的 MenuGrove 并重新打开。原来的应用列表和代理设置会保留。首次升级需要手动安装，之后可以在应用内完成。

- 点击菜单栏指标，打开右上角的管理窗口。左下角显示当前版本和「检查更新」。建议从可写的「应用程序」目录运行，避免直接在 DMG 中更新。
- 从 v0.2.0 开始，启动后由 [Sparkle](https://sparkle-project.org/) 安排检查，默认约每 24 小时访问一次 GitHub Releases。取消「自动检查」后可随时手动检查。
- 后台发现新版时，留意菜单栏指标旁的圆点和管理窗口的「查看更新」。阅读更新说明后，可稍后提醒，或确认下载、安装并重启 MenuGrove。无需重启正在使用的 Codex。
- 如果无法检查，先确认网络可以访问 GitHub Releases。若提示签名无效，请停止更新，不要绕过验证。安装失败时可退出 MenuGrove，从 [Releases](https://github.com/ElvesYuki/menugrove/releases) 重新安装已验证的版本。
- 应用内更新使用 Ed25519 签名验证清单和安装包，清单绑定 MenuGrove 的应用标识。首次下载 DMG 时仍应注意以下 macOS 安全提示。

### 首次打开与常见问题

| 遇到的情况 | 处理方法 |
| --- | --- |
| 提示无法验证开发者或 Apple 无法验证 App | 先取消并确认来自本仓库的 Release，核对文件校验值。仅在确认信任且了解风险后，前往「系统设置 → 隐私与安全性」，在安全性区域找到 MenuGrove，点击「仍要打开」并确认。参阅 [Apple 的安全提示说明](https://support.apple.com/zh-cn/102445)。 |
| 没有「仍要打开」选项 | 确认已从「应用程序」尝试打开一次。受管理的 Mac 请联系管理员，也可以按下文从源码构建。无需关闭系统安全功能。 |
| 校验失败、磁盘映像打不开或提示已损坏 | 停止安装，删除下载的副本，从同一个 Release 重新下载 DMG 和校验文件。仍有问题时请[提交问题](https://github.com/ElvesYuki/menugrove/issues)，附上系统版本和报错，隐去密钥及订阅信息。 |
| 提示含恶意软件或会损害电脑 | 停止使用并删除该副本，不要绕过警告。 |
| 打开后没有窗口或 Dock 图标 | MenuGrove 在菜单栏后台运行。查找 CPU、内存和上下行速率，点击展开。菜单栏空间不足时可先切到访达。 |
| Codex 仍然重连 | 用 ⌘Q 完全退出 Codex，确认代理客户端正在运行，核对端口和协议，再从 MenuGrove 启动。参见[重连排查](#为什么点了-codex-还是在重连)。 |

## 用 MenuGrove 启动 Codex

准备好一个正在运行的 HTTP 或 SOCKS5 代理服务。

1. **添加 Codex。** 启动 MenuGrove，点击菜单栏里的 CPU、内存或网速数字。点击面板右上角的「＋」，选择 `Codex.app`。
2. **配置代理。** 点击「＋」旁的滑杆图标，打开「管理应用与代理」，选择左侧的「代理」。建议先选「自动检测」。如果想指定地址，例如本机代理客户端的 HTTP 端口是 `7890`，可选「手动配置」，填写 `127.0.0.1` 和 `7890`，再点击「保存并检测」。请以自己客户端显示的协议和端口为准。
3. **选择「代理必需」。** 回到「应用」页，点击 Codex 右侧的策略名称，选择「代理必需」。这样，端口未响应时你会在启动前看到提示。
4. **从 MenuGrove 打开 Codex。** 如果 Codex 正在运行，先保存工作，用 ⌘Q 完全退出，再从 MenuGrove 面板点击 Codex。

> **启动应用和切换窗口有区别。** 每次完全退出 Codex 后，要带上 MenuGrove 的代理设置，请从菜单栏面板启动。直接从 Dock 或访达启动会沿用原来的启动方式，MenuGrove 不会拦截。

### 为什么点了 Codex 还是在重连？

- **如果 Codex 已经在运行**，点击「打开」只会将原窗口带到前台。要应用新的代理设置，请先保存工作，用 ⌘Q 完全退出 Codex，再从 MenuGrove 点击「打开」。
- **面板显示「端口不可达」** 时，先确认代理客户端正在运行，再核对协议、地址和监听端口。
- **「端口可达」** 表示 TCP 连接成功，代理协议仍未确认。**「协议已确认」** 表示本机代理通过了 SOCKS5 握手或 HTTP 隧道验证。两者都不能证明 Codex 的实际流量经过代理。

### 查看应用使用的节点

运行中的应用会在面板和管理页显示路由。把鼠标停在路由文字上可查看来源和完整列表。打开窗口时约每 2 秒采样一次，关闭后停止。

- **节点名 / 直连** 来自本机 Clash 兼容接口的 `/connections`。按应用包内的进程路径、匹配的 TCP 源地址与端口、可唯一识别的进程名归属连接，显示连接链首项。一个应用可以同时显示多个节点和直连。只代表接口中能识别的连接。
- **已连代理 · 节点未知** 表示 macOS 检测到该应用或包内子进程与配置的代理地址建立了 TCP 连接。适用于不同客户端的 IP 地址和 localhost。系统连接表无法说明代理最终选了哪个出口。
- **近期** 是可选的统计补充。未指定控制接口且 FlClash 正在运行时，只读本机统计库中匹配进程名的当天流量计数，显示近 15 秒有增量的路由。首次采样只建立基线，数据可能延迟。
- **上次** 表示这次还没有新数据。面板与管理页共享每个应用上次观察到的节点或直连结果，重新打开即显示。记录只保留在内存中，退出 MenuGrove、变更代理配置或路由来源时清空，移除应用时清除该应用的记录。
- **路由未知** 表示没有足够信息。空闲、同名进程、未暴露连接信息、TUN 或系统权限限制都可能导致无法识别。不会据此推断直连。

在「管理应用与代理 → 应用 → 路由来源」可单独指定本机兼容接口的控制端口和可选密钥，无需改动启动用的代理地址。独立来源仅本次运行有效。「恢复自动」会跟随代理设置中的「兼容 API」，其他模式采用系统连接检测及可用的统计补充。请只填写可信的本机控制端口。MenuGrove 不会开启控制接口、修改代理规则或将连接历史写入磁盘。

### 检查代理能否联网

打开管理窗口的「代理」页，保存设置后点击「联网诊断」。只有主动点击时，MenuGrove 才会通过当前选定的代理向 `https://chatgpt.com/` 发送 HTTPS HEAD 请求。请求不带账号 Cookie 或控制接口密钥，不跟随重定向，也不允许代理失败后自动直连。

看到 HTTP 状态码表示目标站点响应了这次诊断。401 或 403 说明站点拒绝了请求。这个结果不代表 Codex 已登录、会话稳定，或应用本身采用了相同的代理配置。诊断不会修改启动策略。

### 登录时启动

管理窗口左下角提供「登录时启动」开关。新安装默认关闭，应用会读取系统已有的登录项状态。开启后如果 macOS 要求批准，点击「前往批准」进入系统设置。关闭开关即可取消注册。建议从固定安装位置运行后再开启。

## 其他应用也能用

所有应用共用一套代理地址和绕过规则，启动策略可以逐个设置。

| 使用场景 | 启动策略 | 代理端口可达 | 端口不可达或未配置 |
| --- | --- | --- | --- |
| Codex 启动前必须通过端口检测 | 代理必需 | 传入代理设置并启动 | 阻止启动并提示 |
| 编辑器有代理就用，没有也能打开 | 自动检测 | 传入代理设置并启动 | 按原环境启动 |
| 浏览器保持原来的设置 | 默认启动 | 按原环境启动 | 按原环境启动 |

你可以把应用拖入管理窗口，或点击「＋」添加。首次运行时，如果 Mac 已安装 ChatGPT，MenuGrove 会自动把它加入列表。

点击菜单栏数字，面板会从刘海处展开。没有刘海的 Mac 也能使用，面板位于屏幕顶部中央。搜索应用并点击对应条目，启动或切换成功后面板会自动收起。按 Esc、点击面板外部或再次点击菜单栏数字也能收起。

## 代理配置

MenuGrove 使用已有的 HTTP 或 SOCKS5 代理服务。你可以按自己的使用方式选择配置来源，无需绑定某个代理客户端。

| 配置来源 | 适用场景与读取方式 |
| --- | --- |
| 自动检测 | 依次检查系统静态代理、运行中的客户端、自定义备用地址和本机常用端口。管理窗口会显示检测来源。 |
| 系统代理 | 只读取 macOS 的静态代理，按 HTTPS、HTTP、SOCKS 的顺序选择。不解析 PAC、认证信息或系统例外列表。 |
| 导入配置文件 | 从 YAML 或 JSON 提取本机监听端口。重复端口字段、越界端口和不完整的引号会导致导入失败。源文件改动后需重新导入。 |
| 手动配置 | 指定 HTTP 或 SOCKS5，填写主机名或 IP 地址和端口。 |
| 兼容 API | 从支持 Clash 兼容接口的本机客户端读取当前端口和运行模式。使用 `127.0.0.1` 的控制端口，默认为 `9090`。 |

### 自动检测如何选择代理

1. **系统代理优先。** 只要 macOS 配置了有效的静态代理，就使用该地址。即使端口未响应，也不会擅自换到其他服务。
2. **读取运行中的客户端。** 如果没有静态代理，MenuGrove 会尝试从 FlClash、Clash Party 和 Clash Verge Rev 的默认运行配置中提取本机监听端口。若多个客户端的可达地址或协议不同，会提示手动选择。
3. **检查备用地址。** 如果你修改过默认的 HTTP 地址 `127.0.0.1:7890` 或协议，MenuGrove 会先检测你指定的备用地址。
4. **识别常用端口。** 仍未找到代理时，只检查 `127.0.0.1` 上的 `7890、7897、7891、7892、1080、1086、1087、2080、10808、10809、6152、6153、8080、8888`。按列出的顺序选择首个通过协议检测的端口，优先尝试免认证 SOCKS5，再尝试 HTTP CONNECT。未修改的默认端口也要通过这一步。

从运行客户端读取的端口和常用端口必须通过协议检查。检查本机 HTTP 端口时，MenuGrove 在 `127.0.0.1` 上短暂开启随机端口，要求 CONNECT 隧道传回本次校验标记。SOCKS5 使用免认证握手。拒绝回环隧道的客户端可能无法被自动识别，可改用手动配置。

系统、手动、文件及 API 指定的地址仍按 TCP 可达性决定是否传入环境变量。对 `127.0.0.1` 额外显示协议检查结果。远程地址不做本机回环验证。常用端口检测不扫描局域网，不发送密钥。协议响应不能证明服务身份或实际出口。使用自定义端口、需要固定代理或不希望探测其他端口时，请选择「手动配置」。指定系统代理、文件或 API 来源也不会扫描。

这里的「自动检测」决定**从哪里读取代理地址**，应用列表里的「自动检测」决定**端口不可达时是否仍然启动**。

面板和管理窗口共享进行中的检测，界面可复用最近 3 秒的结果，显示期间每 30 秒刷新。手动刷新或使用代理策略启动新应用前不会使用已完成的缓存结果。运行配置文件按修改时间、大小与文件标识缓存提取出的端口，手动导入始终重新读取。

<details>
<summary>导入配置后，DNS 和绕过规则会一起生效吗？</summary>

文件导入只提取端口。MenuGrove 依次查找顶层整数字段 `mixed-port`、`port`、`socks-port`，选择第一个启用的端口，主机固定为 `127.0.0.1`。混合端口按 HTTP 使用。支持最大 8 MB 的 UTF-8 YAML 或 JSON。YAML 仅支持独立行的简单字段，不展开锚点或嵌套结构。

MenuGrove 不保存原文件、节点或订阅，不导入 DNS、分流规则或绕过列表。代理客户端仍按自己的配置处理收到的请求。应用侧绕过规则可选「交由代理服务处理」「仅本机」「本机和局域网」或「自定义」。

兼容 API 仅向本机控制端口发送只读请求 `GET /configs` 和 `GET /connections`。请使用可信的端口。可选的 Bearer 密钥仅留在内存中，重启后需重新填写。

</details>

<details>
<summary>启动时具体改了什么？</summary>

MenuGrove 通过 macOS 的 `NSWorkspace` 打开原应用，Dock 中显示原应用的图标。仅在策略允许且端口可达时，才为新启动的进程传入代理环境变量。

- HTTP 使用 `HTTPS_PROXY`。SOCKS5 使用指向 `socks5h://` 的 `HTTPS_PROXY` 和 `ALL_PROXY`。
- `NO_PROXY` 默认为空，按所选绕过规则填写。部分应用会忽略环境变量或 CIDR 规则，子进程也可能继承这些变量。
- 「默认启动」保留应用原有的网络行为，仍可能遵循系统代理。

MenuGrove 不修改系统 DNS、TUN、全局环境、壁纸或目标应用文件。移除列表条目不会卸载应用，退出 MenuGrove 也不会停止已启动的应用。

</details>

## 菜单栏指标

菜单栏数据每秒更新，反映整台 Mac 的负载和网速，不能用来判断某个应用是否走了代理。

- **CPU** 显示处理器使用率。
- **MEM** 估算物理内存占用，按内部页减去可清除页，再加有线页和压缩器占用计算。
- **↓ / ↑** 分别显示下载和上传速率。汇总 `en` 和 `pdp_ip` 接口，避免重复计算 VPN 隧道和回环流量。K、M、G 使用十进制字节单位。

## 从源码构建

需要 macOS 15 或更高版本，以及 Xcode 16 或更高版本。可以用 Xcode 打开 `Package.swift`，也可以在项目根目录运行以下命令。

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test -j 3
./scripts/build.sh
open .build/MenuGrove.app
```

构建脚本生成本机临时签名的应用包，不会自动安装或公证。要保留应用，可以把 `.build/MenuGrove.app` 复制到 `~/Applications`。

### 打包与发布（维护者）

运行 `./scripts/package-dmg.sh v0.2.0` 可在 `.build/dist/` 生成通用 DMG 和 SHA-256 文件。脚本从版本标签读取应用版本，分别编译两个架构，合并签名后挂载验证。

发布新版本前，更新 [发布说明](scripts/release-notes.md) 并将改动合入 `main`。在已同步的 `main` 上创建并推送一个未使用的版本标签（例如 `git tag v0.2.1` 和 `git push origin v0.2.1`）。推送标签会触发[自动发布工作流](.github/workflows/release.yml)，测试和安装包检查通过后将公开发布。不要移动已发布的标签。

SwiftPM 首次构建会下载固定版本的 Sparkle 并核对 SHA-256。发布时，独立签名作业使用 GitHub Actions Secret `MENUGROVE_ED25519_KEY` 和官方工具，从 DMG 与同一份发布说明生成签名的 `appcast.xml`。版本号须递增，构建号沿用旧版之后的序列，例如 0.2.0 对应 4.2.0。请保护签名私钥和工作流写入权限，禁止将私钥提交到仓库。丢失密钥时须停止自动发布，通过可验证渠道手动安装带新公钥的版本。

## 配置与恢复

配置保存在 `~/Library/Application Support/MenuGrove/preferences.json`。旧版地址会转为手动配置，并保留原绕过列表。

启动时会校验配置并在首次运行时建立备份。配置内容改变时，上一个可读版本会写入同目录的 `preferences.backup.json`。重复检测不会覆盖上一版。若配置损坏，MenuGrove 会清空内存中的控制接口密钥，暂停编辑、检测和应用启动。选择「恢复备份」可回到上一版，选择「使用默认配置」会重建空列表和默认代理设置。恢复前，现有文件会另存为 `preferences.original-<UUID>.json`。普通写入失败时可点击「重试保存」。

## 项目结构

- [GroveCore](Sources/GroveCore) 负责应用条目、启动策略和配置模型。
- [MenuGrove](Sources/MenuGrove) 使用 SwiftUI 和 AppKit 实现菜单栏、管理窗口、端口检测与应用启动。
- [GroveCoreTests](Tests/GroveCoreTests) 覆盖策略、配置兼容、备份恢复和指标计算。
- [MenuGroveTests](Tests/MenuGroveTests) 覆盖恢复拦截、检测任务复用和文件缓存失效。

采用 [MIT 许可证](LICENSE)。
