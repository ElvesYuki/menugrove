# [MG-012](../../roadmap/MG-012.md) 应用级代理与重启

登记基线 3305c43，分支 `codex/MG-012-app-proxies`。行为见[应用代理与重启](../../specs/app-proxies.md)。开发者已自查，用户已确认独立审查通过，已授权合并与发布。此前安装的是本地体验版。

## 独立审查清单

- [x] [配置模型](../../../Sources/GroveCore/AppProxy.swift)与[存储](../../../Sources/GroveCore/PreferenceStore.swift)是否保留原有配置，拒绝无效引用，预设关联中禁止删除。核对首次启用前的配置快照。
- [x] [启动逻辑](../../../Sources/MenuGrove/Launcher.swift)是否遵守三种策略，独立地址不可用时不改用全局地址。普通打开不退出应用。
- [x] [重启确认](../../../Sources/MenuGrove/Restart.swift)是否只允许同一位置的单个普通应用实例，取消、拒绝退出、超时、配置变化时能否停止。确认退出后代理异常可能需要手动重新打开。
- [x] [连接详情](../../../Sources/MenuGrove/AppInspector.swift)与[路由](../../../Sources/MenuGrove/AppRoutes.swift)是否区分端口、实际 TCP 连接和出口。外网测速只在点击时触发，不向目标发送兼容接口密钥。
- [x] 回退时退出 MenuGrove，另存整个配置目录，将首次保存的 preferences.before-app-proxies.json 复制为 preferences.json，再启动旧版。旧配置未启用新字段时无需还原。

## 验证

- `swift test -j 3 -Xswiftc -strict-concurrency=complete` 通过 35 项核心测试和 12 项应用测试。覆盖旧文件与备份、预设共享与失效、独立地址和路由缓存。
- `MENUGROVE_VERSION=0.4.0 ./scripts/build.sh` 及 `codesign --verify --deep --strict .build/MenuGrove.app` 通过。仅本地审查包。
- 临时原生应用和回环端口实测默认启动、重复打开不换进程、代理必需阻止启动及退出、取消确认、确认退出重开、指定地址与 NO_PROXY 生效、匹配独立 TCP 首跳并排除全局地址、拒绝退出时保留原实例、自动检测回退。检查管理窗口及详情、编辑、预设表单。
- 未实际重启用户应用，未发送外网诊断请求，未在无刘海设备或 Intel 实机上验收。未逐项点测右键菜单与预设编辑操作。

## 发布前复核

- 全局地址变更时保留独立地址与预设的历史路由，切换控制接口时仍清空。首次启用新配置前核对已有回退快照，损坏或包含新字段时拒绝覆盖原配置。
- 新增两个回归测试，严格并发检查下 36 项核心测试、13 项应用测试通过。正式发布由 MG-013 跟进。
