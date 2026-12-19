# [MG-002](../../roadmap/MG-002.md) 多客户端代理检测

- 工作分支 `codex/MG-002-proxy-discovery`，登记基线 5e39ddc，合入工作分支后为 ea2f25c。保留 MG-001 的界面和 README 改动。
- 自动模式优先采用系统静态代理，其次检查运行客户端的本地配置、自定义备用地址，最后对 14 个固定回环端口进行 SOCKS5 或 HTTP CONNECT 检测。多个已知客户端的可用设置冲突时提示手动选择。客户端配置和备用地址沿用 TCP 检测。未改变保存格式和启动策略。
- `swift test -j 3` 通过 21 项。隔离测试覆盖分段 SOCKS5 和 HTTP 响应、普通 HTTP、超时和过长响应。实机读取 FlClash 和 Clash Party 配置，系统优先级正确，独立检测识别到 7890 的 SOCKS5 响应。临时应用验证了不可达时三种启动策略及已运行时仅切换。
- 内屏和模拟无刘海面板开合通过。`./scripts/build.sh`、签名和安装包二进制比对通过。已授权备份、更新和重启。保留手动来源。
- Clash Verge Rev 根据[项目标识](https://github.com/clash-verge-rev/clash-verge-rev/blob/dev/src-tauri/tauri.conf.json)和[运行配置路径](https://github.com/clash-verge-rev/clash-verge-rev/issues/2411)模拟验证，未用该客户端实测。未验证外接屏及 Codex 实际代理出口。合并前复核工作区差异。
