# [MG-021](../../roadmap/MG-021.md) v0.8.0 通用版

登记 64035fd，基线 4fdc9f6，分支 codex/MG-021-release。用户已独立审查 MG-020，授权发布。Codex 自审打包与发布说明，沿用原工作流与签名权限。

- 严格并发检查下 89 项测试通过。HTTP CONNECT、SOCKS5 拒绝转发及临时目录恢复复测通过。未测范围见 [MG-020](../MG-020/task.md)。
- ./scripts/build.sh、./scripts/package-dmg.sh v0.8.0 通过。挂载确认 arm64、x86_64、更新公钥、临时签名和 SHA-256。hdiutil 的参数弃用提示不影响结果。
- Sparkle 确认 8.7.0 < 8.8.0（开发版）< 9.8.0（正式版）< 9.8.1。未实际升级本机、未进行 Apple 公证。
- [v0.8.0](https://github.com/ElvesYuki/menugrove/releases/tag/v0.8.0) 指向 95c6424。[本次 Actions](https://github.com/ElvesYuki/menugrove/actions/runs/51745342435) 等待 macOS 运行器，确认仍排队后取消。由标签导出的干净源码配合已核对校验值的 Sparkle 2.11.0 缓存复测 89 项，生成通用包。使用专用密钥本机签名、仓库公钥复验并通过 GitHub CLI 发布。后续工作流不变。
- 最新正式版三个公开附件与上传文件逐字节相同。更新清单及安装包 Ed25519 签名、标识、公钥、应用临时签名、双架构和最低 macOS 15.0 均通过。DMG SHA-256 为 d5c0352d50488815093fc07c2410614b1b4f3e6c1ad7a598f54d1289711a17c2。
