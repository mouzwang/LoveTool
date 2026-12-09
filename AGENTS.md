# AGENTS.md - 爱情工具箱 (LoveTool) 研发与 Agent 操作规范

> 本规范为本项目所有参与开发的 AI Agent（包括 Codex、Antigravity、Claude 等）以及人类开发者的权威指南。任何在本项目上工作的 Agent 在开始工作前**必须阅读并无条件遵守**本规范。

---

## 🚨 核心刚性研发准则（Mandatory Rules）

### 1. 【核心规则】改动必留记录，架构必须同步
> **用户核心诉求**：每次改动了任何东西之后，必须有一笔明确的记录，并同步更新当前项目的架构和功能模块说明。

任何 Agent 或开发者在完成代码修改（包括但不限于**功能新增、Bug 修复、代码重构、交互优化、数据结构变更**）后，**必须**在交付任务前完成以下两个动作：

1. **在 [`docs/CHANGELOG.md`](docs/CHANGELOG.md) 中追加一笔变更记录**：
   - 记录格式需包含：日期、变更类型（Feature / Bugfix / Refactor / Performance 等）、涉及的文件列表、改动核心逻辑与设计决策、测试验证结果。
2. **在 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) 中同步更新架构与模块说明**：
   - 检查本次改动是否新增了视图/模块、修改了数据模型（SwiftData）、扩展了业务流程（如增加筛选条件、新交互手势等）。
   - 如有变动，**必须立即同步修改** `docs/ARCHITECTURE.md` 对应章节，保持架构与功能说明与最新代码 100% 同步。
   - **严禁代码已修改而架构文档处于滞后或脱节状态。**

### 2. 【核心规则】严禁让用户充当测试员，UI 与交互改动必须先完成自动化端到端测试与视觉自检（Zero User-QA Policy）
> **用户核心诉求**：用户绝不应当充当功能的“第一测试员”。Agent 不能写完代码跑个单元测试就直接扔给用户测试，必须自己根据需求完成端到端自动化真机/模拟器测试并验证无误后才可交付。

任何 Agent 或开发者在涉及 **UI 界面、用户操作、键盘算式、交互手势、业务流转** 等前端逻辑修改时，**必须**遵守以下规范：

1. **编写/更新端到端自动化 UI 测试（XCUITest）**：
   - 在 `LoveToolUITests` 中编写或扩展覆盖完整用户交互路径的自动化测试用例（如点击流程、按键切换、公式显隐、数值实时计算等）；
   - 执行自动化测试，严格验证各步骤断言（包括但不限于元素存在性、动态文本更新、按键标签流转、列表入账验证）。
2. **截取真实运行画面自检**：
   - 必须通过测试截取实际运行界面截图，直观核验组件排版、颜色样式、是否有异常边框或多余弹层等视觉表现。
3. **确认全部断言通过且画面符合预期后再交付**：
   - 严禁在未经端到端测试验证、未确认真实 UI 效果的情况下直接交付用户验收；
   - 交付时需汇报自动化测试执行结果或提供关键界面验证结论。
4. **判断失败归属**：UI 测试失败时，必须先在 `main` 上用同样条件复现一次，确认是本次改动引入还是既有失败，再决定修还是记录。既有失败不得悄悄算作通过。

---

## 二、 工程上下文与技术栈

* **工程主目录**：[`/Users/yusir/my_project/love-tool`](.)
* **Xcode 工程**：[`LoveTool.xcodeproj`](LoveTool.xcodeproj)（由 `project.yml` 通过 `xcodegen` 管理，**不要手工编辑 `project.pbxproj`**）
* **开发语言**：Swift 5.9+ / iOS 17.0+
* **核心架构**：SwiftUI + SwiftData 原生架构，双式记账模型驱动，零云端离线运行
* **设计系统**：严格统一使用 [`Core/Theme/AppTheme.swift`](LoveTool/Core/Theme/AppTheme.swift)

---

## 三、 代码分层与模块边界

```
love-tool/
├── LoveTool/                       # 主 app
│   ├── App/                        # 启动引导 (AppBootstrapper) 与 ModelContainer 注入
│   ├── Core/                       # 跨工具基础设施
│   │   ├── Theme/                  # AppTheme 色彩、字体、圆角与通用组件样式
│   │   ├── Database/               # SwiftData 实体模型、Schema 显式迁移计划、容器
│   │   └── ToolRegistry/           # ToolboxTool 协议 + ToolRegistry（新增工具只改这里）
│   ├── Domain/                     # 领域逻辑与 LedgerMath 财务高精度计算
│   ├── Features/                   # 业务特性模块
│   │   ├── Toolbox/                # 工具箱首页（RootView，渲染注册表）
│   │   ├── Ledger/                 # 记账工具：账本、资产、统计、流水、周期、快捷记账、AI 助理
│   │   ├── Memories/               # 回忆
│   │   ├── Growth/                 # 改进自己
│   │   └── Settings/               # 偏好设置、局域网同步、随手记导入
│   ├── Migration/                  # 随手记导入器（唯一的外部数据入口）
│   └── Sync/                       # 局域网 Bonjour P2P 增量同步引擎与 ChangeJournal
├── LoveToolWidget/                 # 桌面组件
├── LoveToolTests/  LoveToolUITests/  TestSupport/
├── docs/  scripts/
└── project.yml  AGENTS.md  README.md
```

### 新增一个工具的做法

1. 在 `Features/` 下新建目录，写工具自己的根视图。
2. 新建 `XxxTool.swift`，实现 `ToolboxTool`（id / title / subtitle / symbol / tint / `makeView(isActive:)`）。
3. 在 `Core/ToolRegistry/ToolRegistry.swift` 的 `ToolRegistry.all` 里加一行。

**不要改 `Features/Toolbox/RootView.swift`** —— 首页只遍历注册表，不硬编码任何工具。

---

## 四、 关键开发与实现规范

### 1. 数据模型与持久化规范
* 修改任何 `Core/Database/LedgerModels.swift` 结构时，**必须递增 Schema 版本**并在 `Core/Database/LedgerSchema.swift` 中配置相应的 `SchemaMigrationPlan`。
* 严禁无迁移直接修改 Schema，以防止用户设备已有数据损坏。
* 涉及金额计算必须通过 [`LedgerMath`](LoveTool/Domain/LedgerMath.swift)，杜绝直接使用 Double 浮点做简单等值比较。

### 2. UI 与交互规范
* 遵循 iOS 原生人机交互指南，保持 120Hz 丝滑流畅。
* 弹窗、键盘和交互转场需遵循生命周期管理，避免系统软键盘遮挡输入。
* 浮动操作按钮需复用滚动渐隐（Option B）等已验证的优雅交互机制。

### 3. 构建与测试指令
在仓库根目录下：
* **生成工程**（改了 `project.yml` 或增删源文件后必须执行）：
  ```bash
  xcodegen generate
  ```
* **运行编译与测试**：
  ```bash
  xcodebuild -project LoveTool.xcodeproj \
    -scheme LoveTool \
    -destination 'platform=iOS Simulator,name=iPhone 16' \
    test
  ```
* **只跑单元测试**（改动不涉及 UI 时）：
  ```bash
  xcodebuild -project LoveTool.xcodeproj -scheme LoveTool \
    -destination 'platform=iOS Simulator,name=iPhone 16' \
    -only-testing:LoveToolTests test
  ```
* **只跑一个 UI 测试类**（排查时）：加 `-only-testing:LoveToolUITests/类名`。

> ⚠️ 在受限沙箱里 `xcodebuild` 会因 `swift-plugin-server produced malformed response` 失败，这是沙箱拦了 Xcode 宏插件，不是代码问题，需要放开权限后重跑。

### 4. 自动续签（launchd）
* 任务标签 `com.yusir.lovetool.auto-resign`，每 6 小时检查一次，签名剩余不足 48 小时时自动重签并覆盖安装到 iPhone。
* 机器相关配置（`TEAM_ID`、`DEVICE_ID`）写在 **git 忽略的** `scripts/auto_resign.conf` 里，模板见 `scripts/auto_resign.conf.example`。
* 改了工程名 / bundle id / 目录位置后**必须**重装：
  ```bash
  ./scripts/install_auto_resign.sh --install
  ./scripts/install_auto_resign.sh --status
  ```

---

## 五、 命名约定

本项目最早是复刻 iCost 的记账软件，后来演变成多工具的「爱情工具箱」。2026-12-09 的重构把绝大多数历史命名清掉了，但有两类名字**故意保留**，不要"顺手修正"：

### 已统一为 LoveTool 的标识（可以改，保持一致即可）

| 层次 | 现值 |
|---|---|
| 目录 / 工程 / target / scheme | `love-tool` / `LoveTool` |
| 测试 target | `LoveToolTests` / `LoveToolUITests` |
| Bundle ID | `com.yusir.lovetool`（`.tests` / `.uitests` / `.widget`） |
| App Group | `group.com.yusir.lovetool` |
| URL Scheme | `lovetool://` |
| Bonjour 服务 | `_lovetool._tcp` |
| UserDefaults 前缀 | `lovetool.*` |
| launchd 标签 | `com.yusir.lovetool.auto-resign` |

### 保留的历史包袱（**不要改**）

1. **`CategoryAssets/` 里的图标素材**：219 个分类图标是当年从 iCost 导出的美术资源，文件名（`food_11.png`、`icon_112.png` 等）是自动生成的无语义编号。素材本身可用，改名没有收益。
2. **`Assets.xcassets` 里的 `account-type-*` 图片**：同理，是从原 app 提取的品牌/账户类型图标。

### 改名时的连带项

改任何运行时标识时，必须同时检查：

- `Info.plist`（URL scheme、Bonjour、快捷方式 type）
- `.entitlements`（App Group）
- Swift 里的所有调用点（用 `grep -rn` 全局搜一遍，**包括 `scripts/`**）
- **3 个 `.shortcut` 文件**：它们是**已签名二进制**，bundle id 压缩编码在内部，无法直接改，必须用 `scripts/shortcuts/build_*.py` 重新生成后再 `shortcuts sign --mode anyone` 签名。

---

## 六、 文档归档与维护规范

* 所有的活跃权威文档均收敛于 `docs/` 目录：
  - `docs/ARCHITECTURE.md`：最新的架构与功能模块规格说明。
  - `docs/CHANGELOG.md`：完整的演进与改动历史。
* 严禁直接在项目根目录随意堆放临时的 `.md` 草案；任何开发阶段的专项设计方案在落地合入代码后，应将其实施结论沉淀至 `docs/ARCHITECTURE.md`，并将草案移至 `docs/archive/` 归档。
* `docs/CHANGELOG.md` 是**历史记录**：其中的旧路径、旧 target 名（`LedgerReplica`、`icost-native`）是当时的真实状态，**不要回改**，只追加新条目。

## 七、 隐私与一次性数据操作边界

* 仓库文档、默认配置和测试材料不得包含个人账户清单、财务统计、余额、实体 UUID、私人文件路径或名称到目标账本的映射。仅使用独立合成样例。
* 针对个人设备的一次性余额／归属调整不得写成默认启动修复，不得作为固定产品规则发布；已经完成的操作应移除执行入口，保留必要的结构兼容与数据保护。
* 提交前检查 README、历史记录、测试夹具与应用启动逻辑，清理当前文件不等于清理 Git 历史。历史重写及强制推送必须取得明确授权。
