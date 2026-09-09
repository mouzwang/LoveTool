# AGENTS.md - 喵喵记账 (LedgerReplica) 研发与 Agent 操作规范

> 本规范为本项目所有参与开发的 AI Agent（包括 Codex、Antigravity、Claude 等）以及人类开发者的权威指南。任何在本项目上工作的 Agent 在开始工作前**必须阅读并无条件遵守**本规范。

---

## 🚨 核心刚性研发准则（Mandatory Rules）

### 1. 【核心规则】改动必留记录，架构必须同步
> **用户核心诉求**：每次改动了任何东西之后，必须有一笔明确的记录，并同步更新当前项目的架构和功能模块说明。

任何 Agent 或开发者在完成代码修改（包括但不限于**功能新增、Bug 修复、代码重构、交互优化、数据结构变更**）后，**必须**在交付任务前完成以下两个动作：

1. **在 [`docs/CHANGELOG.md`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/docs/CHANGELOG.md) 中追加一笔变更记录**：
   - 记录格式需包含：日期、变更类型（Feature / Bugfix / Refactor / Performance 等）、涉及的文件列表、改动核心逻辑与设计决策、测试验证结果。
2. **在 [`docs/ARCHITECTURE.md`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/docs/ARCHITECTURE.md) 中同步更新架构与模块说明**：
   - 检查本次改动是否新增了视图/模块、修改了数据模型（SwiftData）、扩展了业务流程（如增加筛选条件、新交互手势等）。
   - 如有变动，**必须立即同步修改** `docs/ARCHITECTURE.md` 对应章节，保持架构与功能说明与最新代码 100% 同步。
   - **严禁代码已修改而架构文档处于滞后或脱节状态。**

### 2. 【核心规则】严禁让用户充当测试员，UI 与交互改动必须先完成自动化端到端测试与视觉自检（Zero User-QA Policy）
> **用户核心诉求**：用户绝不应当充当功能的“第一测试员”。Agent 不能写完代码跑个单元测试就直接扔给用户测试，必须自己根据需求完成端到端自动化真机/模拟器测试并验证无误后才可交付。

任何 Agent 或开发者在涉及 **UI 界面、用户操作、键盘算式、交互手势、业务流转** 等前端逻辑修改时，**必须**遵守以下规范：

1. **编写/更新端到端自动化 UI 测试（XCUITest）**：
   - 在 `LedgerReplicaUITests` 中编写或扩展覆盖完整用户交互路径的自动化测试用例（如点击流程、按键切换、公式显隐、数值实时计算等）；
   - 执行自动化测试，严格验证各步骤断言（包括但不限于元素存在性、动态文本更新、按键标签流转、列表入账验证）。
2. **截取真实运行画面自检**：
   - 必须通过测试截取实际运行界面截图，直观核验组件排版、颜色样式、是否有异常边框或多余弹层等视觉表现。
3. **确认全部断言通过且画面符合预期后再交付**：
   - 严禁在未经端到端测试验证、未确认真实 UI 效果的情况下直接交付用户验收；
   - 交付时需汇报自动化测试执行结果或提供关键界面验证结论。

---

## 二、 工程上下文与技术栈

* **工程主目录**：[`outputs/icost-native`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native)
* **Xcode 工程**：[`LedgerReplica.xcodeproj`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica.xcodeproj)（由 `project.yml` 通过 `xcodegen` 管理）
* **开发语言**：Swift 5.9+ / iOS 17.0+
* **核心架构**：SwiftUI + SwiftData 原生架构，双式记账模型驱动，零云端离线运行
* **设计系统**：严格统一使用 [`AppTheme.swift`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/DesignSystem/AppTheme.swift)

---

## 三、 代码分层与模块边界

```
outputs/icost-native/LedgerReplica/
├── App/                # 启动引导与 ModelContainer 注入
├── Data/               # SwiftData 实体模型 (@Model) 与 Schema 显式迁移计划
├── Domain/             # 领域逻辑与 LedgerMath 财务高精度计算
├── DesignSystem/       # AppTheme 色彩、字体、圆角与通用组件样式
├── Features/           # 业务特性模块
│   ├── Root/           # 主应用根容器与 TabBar
│   ├── Ledger/         # 账本主页、日流水卡片、当月即时搜索、全局搜索 (GlobalSearchView)
│   ├── Transactions/   # 记账录入器 (TransactionComposer)、算式键盘、交易编辑
│   ├── Accounts/       # 资产大盘、账户创建、自定义拖拽排序 (AccountSortView)
│   ├── Statistics/     # 收支统计与图表分析
│   ├── AIAssistant/    # AI 智能助理、语音输入与记账 Tool-Calling
│   └── Settings/       # 偏好设置、局域网同步 (LanSyncSettingsView)
├── Migration/          # 历史数据幂等迁移与清洗引擎
└── Sync/               # 局域网 Bonjour P2P 增量同步引擎与 ChangeJournal
```

---

## 四、 关键开发与实现规范

### 1. 数据模型与持久化规范
* 修改任何 `Data/LedgerModels.swift` 结构时，**必须递增 Schema 版本**并在 `Data/LedgerSchema.swift` 中配置相应的 `SchemaMigrationPlan`。
* 严禁无迁移直接修改 Schema，以防止用户设备已有数据损坏。
* 涉及金额计算必须通过 [`LedgerMath`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Domain/LedgerMath.swift)，杜绝直接使用 Double 浮点做简单等值比较。

### 2. UI 与交互规范
* 遵循 iOS 原生人机交互指南，保持 120Hz 丝滑流畅。
* 弹窗、键盘和交互转场需遵循生命周期管理，避免系统软键盘遮挡输入。
* 浮动操作按钮需复用滚动渐隐（Option B）等已验证的优雅交互机制。

### 3. 构建与测试指令
在 `outputs/icost-native` 目录下：
* **生成工程**：
  ```bash
  xcodegen generate
  ```
* **运行编译与测试**：
  ```bash
  xcodebuild -project LedgerReplica.xcodeproj \
    -scheme LedgerReplica \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
    test
  ```

---

## 五、 文档归档与维护规范

* 所有的活跃权威文档均收敛于 `docs/` 目录：
  - `docs/ARCHITECTURE.md`：最新的架构与功能模块规格说明。
  - `docs/CHANGELOG.md`：完整的演进与改动历史。
* 严禁直接在项目根目录随意堆放临时的 `.md` 草案；任何开发阶段的专项设计方案在落地合入代码后，应将其实施结论沉淀至 `docs/ARCHITECTURE.md`，并将草案移至 `docs/archive/` 归档。

## 六、 隐私与一次性数据操作边界

* 仓库文档、默认配置和测试材料不得包含个人账户清单、财务统计、余额、实体 UUID、私人文件路径或名称到目标账本的映射。仅使用独立合成样例。
* 针对个人设备的一次性余额／归属调整不得写成默认启动修复，不得作为固定产品规则发布；已经完成的操作应移除执行入口，保留必要的结构兼容与数据保护。
* 提交前检查 README、历史记录、测试夹具与应用启动逻辑，清理当前文件不等于清理 Git 历史。历史重写及强制推送必须取得明确授权。
