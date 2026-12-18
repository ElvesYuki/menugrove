# 项目工作入口

## 项目自定义规则

MenuGrove 是原生 macOS 菜单栏工具箱。产品行为与本机构建步骤见 [README](README.md)。
保持 macOS 15 兼容，使用 Xcode 16 或更高版本。GroveCore 负责模型与策略，
MenuGrove 负责界面、系统检测与应用启动。核心逻辑测试放在 Tests/GroveCoreTests。

### 代理与用户数据

- 仅为新启动的目标应用设置代理环境变量。已运行的应用只切换到前台，不强制重启。
- 不修改系统 DNS、TUN、全局环境或目标应用文件。端口可达不代表流量已通过代理。
- 配置导入只提取所需端口，不保存原文件、节点或订阅。Bearer 密钥仅限内存使用，禁止写入日志、任务卡和测试样例。
- 保持旧配置可读。涉及数据迁移、权限或公共契约变更时按 S 级处理，先明确恢复方案并安排独立人工审查。

### 任务与并行开发

- 以 main 为集成分支，Git 任务卡是分配依据。使用 MG-001 形式的唯一编号和 codex/MG-001-description 形式的分支名。
- 分配卡放在 docs/roadmap/，随首个任务创建。登记合入后，从包含登记的基线开工。同机并行使用独立 worktree。
- 除文件范围外，按需登记共享资源。偏好设置用 config:preferences，代理与启动契约分别用 contract:proxy 和 contract:launch-policy，
  应用共享状态用 ui:app-state，包清单与打包流程用 build:swift-package。重叠时先确认唯一写入人和释放条件。

### 验收

按改动范围选用 README 中的命令，记录实际结果与未测项。执行前设置
`export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。

- 核心逻辑变更运行 `swift test -j 3`，覆盖策略分支、配置兼容或指标计算等相关场景。
- 应用及打包变更运行 `./scripts/build.sh`，检查本地应用包和临时签名。安装、公证和发布需要另行授权。
- 界面变化手动检查有无刘海时的定位及面板收起。启动行为变化核对已运行和未运行两种状态，以及端口不可达时三种策略的结果。

<!-- project-collaboration:entry:start -->
## 协作入口

模式：solo。阅读 [协作约定](docs/governance/collaboration.md) 和 [任务模板](docs/templates/task.md)。
项目硬约束优先，遇到规则冲突先核对，不自行放宽。任务登记见 docs/roadmap/，实施记录见 docs/changes/。
先核对集成分支的任务登记、写入范围和共享资源，再按需读取模块规则和代码。
如有冲突，停止受影响的修改并联系负责人。未核实的状态不视为授权。
结束时说明已验证、未验证和下一步。只在关键变化、交接或交付时更新记录。
<!-- project-collaboration:entry:end -->
