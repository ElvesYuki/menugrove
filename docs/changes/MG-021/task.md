# [MG-021](../../roadmap/MG-021.md) v0.8.0 通用版

登记 64035fd，基线 4fdc9f6，分支 codex/MG-021-release。用户已独立审查 MG-020，授权发布。Codex 自审打包与发布说明，沿用原工作流与签名权限。

- 严格并发检查下 89 项测试通过。HTTP CONNECT、SOCKS5 拒绝转发及临时目录恢复复测通过。未测范围见 [MG-020](../MG-020/task.md)。
- ./scripts/build.sh、./scripts/package-dmg.sh v0.8.0 通过。挂载确认 arm64、x86_64、更新公钥、临时签名和 SHA-256。hdiutil 的参数弃用提示不影响结果。
- Sparkle 确认 8.7.0 < 8.8.0（开发版）< 9.8.0（正式版）< 9.8.1。未实际升级本机、未进行 Apple 公证。
