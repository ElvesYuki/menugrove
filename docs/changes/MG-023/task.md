# [MG-023](../../roadmap/MG-023.md) 发布 v0.9.0

基线 ddb66fe，分支 codex/MG-023-release。用户授权发布，Codex 自审。沿用原签名和工作流权限。

- 合并前严格并发测试 95 项通过，界面与地区回归见 [MG-022](../MG-022/task.md)。
- ./scripts/build.sh 和 ./scripts/package-dmg.sh v0.9.0 通过。arm64 和 x86_64、挂载签名、公钥及 SHA-256 通过。原生包四语言各 426 条与源码一致。hdiutil 的弃用提示不影响验证。
- Sparkle 版本比较通过，9.8.0 < 9.9.0 < 10.9.0 < 10.9.1。未实际执行应用内升级、Intel 真机验证或 Apple 公证。
