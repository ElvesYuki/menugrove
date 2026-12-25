# [MG-023](../../roadmap/MG-023.md) 发布 v0.9.0

基线 ddb66fe，分支 codex/MG-023-release。用户授权发布，Codex 自审。沿用原签名和工作流权限。

- 合并前严格并发测试 95 项通过，界面与地区回归见 [MG-022](../MG-022/task.md)。
- ./scripts/build.sh 和 ./scripts/package-dmg.sh v0.9.0 通过。arm64 和 x86_64、挂载签名、公钥及 SHA-256 通过。原生包四语言各 426 条与源码一致。hdiutil 的弃用提示不影响验证。
- Sparkle 版本比较通过，9.8.0 < 9.9.0 < 10.9.0 < 10.9.1。未实际执行应用内升级、Intel 真机验证或 Apple 公证。
- [v0.9.0](https://github.com/ElvesYuki/menugrove/releases/tag/v0.9.0) 指向 0c8edb2。[本次工作流](https://github.com/ElvesYuki/menugrove/actions/runs/51754720362) 等待 macOS 运行器。使用标签导出的干净源码和经校验的 Sparkle 2.11.0 缓存重跑 95 项测试，通用 DMG 复验通过。使用已有专用密钥本地签名，取消仍在排队的任务后通过 GitHub CLI 发布，后续工作流保持不变。
- 从 latest 地址下载三个公开附件，与上传文件逐字节一致。更新清单与 DMG 的 Ed25519 签名、应用标识、公钥、构建号 10.9.0、应用临时签名、两种架构的最低 macOS 15.0 以及四种语言各 426 条均已验证。DMG SHA-256 为 148c8b131952de4e3a3a54645ed3aa1da807dc03a3cf2d29383ccbce5956d70c。
