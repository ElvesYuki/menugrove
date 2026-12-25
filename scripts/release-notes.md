### v0.9.0 · 四种界面语言与菜单栏优化

- **个性化 → 显示语言** 可跟随系统或选择简体中文、繁體中文、English、日本語。退出并重新打开 MenuGrove 后生效。系统对话框和更新器可能沿用系统语言。
- **刘海面板** 调整展开和收起动画，优化紧凑布局下的节点名称显示，统一管理窗口深浅色样式。
- **后台监控** 面板和管理窗口关闭时，整机指标约每两秒采样一次，打开时约每秒一次。减少重复刷新，代理健康检查频率保持不变。

v0.2.0 及以上可在管理窗口点击「检查更新」。正式构建号 10.9.0 高于 v0.9.0 开发版的 9.9.0。v0.1.0 请手动下载安装包。

**English** · Choose a language in Appearance → Language and reopen MenuGrove. This release also refines the notch animation, improves compact layouts and reduces background sampling. [Installation and troubleshooting](https://github.com/ElvesYuki/menugrove/blob/v0.9.0/README.en.md)

MenuGrove 是解决 Mac 上 Codex 反复重连的菜单栏启动工具。它只为新启动的应用传入代理环境变量，保留原应用、Dock 图标和系统网络设置。支持按应用设置启动策略、查看可识别的路由和最近使用的节点。

### 下载安装

**Universal 通用版 · macOS 15 及以上**。安装包同时包含 Apple Silicon（arm64）和 Intel（x86_64）原生版本，macOS 会自动选择，无需区分芯片。

1. 在下方 Assets 选择名称含 **Universal** 的 DMG。文件下载后名为 `MenuGrove.dmg`。如需校验，同时下载对应的 SHA-256 文件（保存为 `MenuGrove.dmg.sha256`），在下载目录运行 `shasum -a 256 -c MenuGrove.dmg.sha256`。若校验失败，请停止安装并重新下载。
2. 打开 DMG，将 MenuGrove 拖入 Applications，推出磁盘映像，再从「应用程序」打开。更新时先退出旧版。
3. 点击菜单栏中的 CPU、内存和网速数字，添加 Codex，检查本机代理端口，完全退出 Codex 后从 MenuGrove 启动。

### 首次打开和故障处理

本包采用临时签名，未使用 Developer ID 签名，也未经过 Apple 公证。若系统仅提示无法验证开发者，确认来源和校验结果、了解风险后，可在「系统设置 → 隐私与安全性」找到 MenuGrove，点「仍要打开」。如提示损坏、含恶意软件或将损害电脑，请停止安装，不要绕过警告。

若仍重连，请检查代理客户端是否运行、代理协议和端口是否正确，在「管理应用与代理 → 代理」选择「联网诊断」。端口可达或站点有响应都不能保证 Codex 会话稳定。

[图文安装及排查指南](https://github.com/ElvesYuki/menugrove#下载安装) · [Apple 安全提示说明](https://support.apple.com/zh-cn/102445)
