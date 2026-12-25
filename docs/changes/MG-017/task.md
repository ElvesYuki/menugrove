# [MG-017](../../roadmap/MG-017.md) v0.6.0 通用版

- 登记基线 b14e771，分支 codex/MG-017-release。用户授权合并、推送与发布，Codex 自审更新顺序、安装说明和原有签名权限。未改变工作流、签名密钥或本机安装。
- MG-016 严格并发及 67 项测试、隔离窗口复测通过。默认构建和 ./scripts/package-dmg.sh v0.6.0 通过。挂载检查 arm64、x86_64、公钥、应用签名及校验和。hdiutil 报挂载参数弃用提示，执行成功。
- Sparkle 版本比较器验证 6.5.0 < 6.6.0（开发版）< 7.6.0（正式版）< 7.6.1。未执行实际应用内升级、Intel 真机测试或 Apple 公证。
- [v0.6.0](https://github.com/ElvesYuki/menugrove/releases/tag/v0.6.0) 发布提交 dfcbb6d。[Actions 51722677661](https://github.com/ElvesYuki/menugrove/actions/runs/51722677661) 的测试和通用包构建成功。签名任务持续等待 macOS 运行器，确认仍排队后取消本次运行。使用同次构建的原始 DMG、发布说明及固定校验值的 Sparkle 2.11.0 工具在本机签名，公钥复验通过后通过 GitHub CLI 发布。未修改后续工作流。
- 已确认最新公开正式版，latest/download 三个附件与发布文件逐字节一致。清单及安装包 Ed25519 验签、应用标识、公钥、临时签名、版本与双架构最低系统 15.0 通过。DMG SHA-256 为 0db264ed0d311e14296174584696e67a8dd87244a8712c731e74bf96a13a75fc。
