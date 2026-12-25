# [MG-015](../../roadmap/MG-015.md) v0.5.0 通用版

- 登记基线 5130aa3，分支 codex/MG-015-release。用户授权合并、推送及发布。自审构建号、说明、签名及权限范围。沿用原发布流程与密钥。
- MG-014 严格并发测试 58 项及隔离应用复测通过。默认构建和 ./scripts/package-dmg.sh v0.5.0 通过，挂载核对 arm64、x86_64、更新公钥、应用临时签名和 SHA-256。hdiutil 报弃用提示，现有参数仍可用。
- Sparkle 比较器验证 5.4.0 < 5.5.0（开发版）< 6.5.0（正式版）< 6.5.1。未替换本机安装版或执行实际升级，未在 Intel 真机运行，未公证。
- [GitHub Actions 51711482719](https://github.com/ElvesYuki/menugrove/actions/runs/51711482719) 构建、签名及发布全部成功。[v0.5.0](https://github.com/ElvesYuki/menugrove/releases/tag/v0.5.0) 指向 66c4bbc，已确认是最新公开正式版。
- 从 latest/download 重新下载三个附件，SHA-256、清单及 DMG 的 Ed25519 验签通过。挂载验证 0.5.0 / 6.5.0、公钥、应用标识、临时签名和双架构最低系统版本 15.0。公开 DMG SHA-256 为 249ec8a55871c00c7c81696dc7534f9223c1b4e3430bea34939c066bc2166aec。
