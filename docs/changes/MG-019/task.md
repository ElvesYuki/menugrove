# [MG-019](../../roadmap/MG-019.md) v0.7.0 通用版

- 登记 de2ce7c，基于 MG-018 的 0516e51 准备发布，分支 codex/MG-019-release。Codex 自审，用户授权合并、推送和发布，合并依赖 MG-018 独立人工审查通过。
- 复核代理失效、独立诊断、通知授权、脱敏与历史保留。严格并发检查下 swift test -j 3 通过 78 项，隔离代理复测通过。未变更工作流、签名密钥、自动更新权限或本机安装。
- ./scripts/build.sh 和 ./scripts/package-dmg.sh v0.7.0 成功。挂载确认 arm64 和 x86_64、应用签名、公钥、SHA-256。hdiutil 提示挂载和卸载参数弃用，执行成功。
- Sparkle 版本比较器确认 7.6.0 < 7.7.0（开发版）< 8.7.0（正式版）< 8.7.1。未执行真实应用内升级、Intel 真机验证或 Apple 公证。
- 用户已独立审查通过。[v0.7.0](https://github.com/ElvesYuki/menugrove/releases/tag/v0.7.0) 对应 7095d29。[本次 Actions](https://github.com/ElvesYuki/menugrove/actions/runs/51734957310) 等待 macOS 运行器约 6 分钟，确认仍排队后取消，未改动工作流。重新下载 Sparkle 等待过久，改用 SHA-256 与 Package.swift 一致的 Sparkle 2.11.0 缓存。从标签导出的干净源码复测 78 项并构建通用包，使用专用密钥签名和仓库公钥复验后通过 GitHub CLI 正式发布。
- 从 latest/download 下载的三个附件与上传文件逐字节一致。清单和 DMG 的 Ed25519 签名、应用临时签名、双架构最低系统 15.0、标识、公钥和版本 0.7.0（8.7.0）均通过。DMG SHA-256 为 41ef31481b0d93971e7e6b94f56e284a9506e0b01cc907beca9e41b0164bd983。
