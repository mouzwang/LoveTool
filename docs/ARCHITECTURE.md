# 爱情工具箱 (LoveTool) 架构与功能模块规格说明书

> **最后更新时间**：2026-12-11
> **代码基线**：[`LoveTool/`](file:///Users/yusir/my_project/love-tool/LoveTool) (Git: `refactor/lovetool`)

---

## 一、 系统定位与技术栈

### 1.1 项目定位
**爱情工具箱（LoveTool）** 是一款 Apple 原生生活工具 App，包含记账、回忆和改进自己。财务与个人素材保存在本机；记账保留双式核算与局域网同步，AI 记账及成长问答使用用户配置的在线模型，回忆地图使用 Apple 地图服务。

### 1.2 核心技术栈
* **目标平台**：iOS 17.0+ (iPhone / iPad)
* **编程语言**：Swift 5.9+
* **UI 框架**：SwiftUI 原生响应式架构，遵循 [`AppTheme.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Theme/AppTheme.swift) 设计规范
* **数据持久化**：财务 SwiftData（当前 Schema V4，迁移链 V2 → V3 → V4；由 [`LedgerMigrationPlan`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerSchema.swift) 管理）
* **回忆存储与图形**：独立 SwiftData `MemorySchemaV1` / `MemoryMigrationPlan`，Application Support 照片目录；RealityKit 非 AR 地球 + Metal 大气着色器。财务 Schema 与迁移链保持不变。
* **设备间通信**：Network.framework (Bonjour / NWBrowser / NWListener) 本地 P2P 增量同步
* **工程构建管理**：XcodeGen ([`project.yml`](file:///Users/yusir/my_project/love-tool/project.yml))，支持秒级无污染生成 `.xcodeproj`


### 1.3 本地 Git 提交身份
* 本个人仓库在 `.git/config` 设置仓库级 `user.name=mouzwang`、`user.email=mouzwang@qq.com`，覆盖全局公司身份。全局 `~/.gitconfig` 保持公司 GitLab 使用的配置不变。
* 该配置只影响本仓库后续提交，不改变历史提交作者，也不自动 commit 或 push；`.git/config` 不纳入版本管理，新克隆的工作目录需要单独设置并通过 `git config --show-origin --show-scope` 与 `git var GIT_AUTHOR_IDENT` 核验。

* **2026-10-06 Git 交付范围**：语音快捷指令、中号成长组件、自动续签扩展校验、自动化测试及同步文档纳入本轮提交，目标远端为 `origin/main`（`mouzwang/MeowLedger`，计划改名为 `LoveTool`）。新提交使用仓库级个人身份；之前 `ab546e1` 随本轮推送，不重写其历史作者。交付检查包括文档镜像一致、差异检查、脚本语法和提交后远端 HEAD 比对。

---

## 二、 目录结构与架构分层

```
love-tool/
├── LoveTool/                        # 主 app
│   ├── App/                         # 应用程序入口与环境生命周期引导
│   │   ├── LoveToolApp.swift        # SwiftUI App 启动入口、ModelContainer 注入
│   │   └── AppBootstrapper.swift    # 数据容器初始化、默认账本与初始分类种子数据
│   ├── Core/                        # 跨工具基础设施
│   │   ├── Theme/AppTheme.swift     # 色彩规范、字体层级、卡片与圆角定义
│   │   ├── Database/                # 数据模型与持久化层
│   │   │   ├── LedgerModels.swift   # SwiftData @Model 核心实体定义
│   │   │   ├── DatabaseProvider.swift # 容器建立与元数据日志恢复
│   │   │   └── LedgerSchema.swift   # Schema 版本控制与显式迁移计划 (V2 -> V3 -> V4)
│   │   └── ToolRegistry/            # 工具注册表：ToolboxTool 协议 + ToolRegistry
│   ├── Domain/                      # 核心业务领域逻辑与计算
│   │   ├── LedgerEnums.swift        # 账户分类、交易类型、收支状态枚举
│   │   ├── LedgerMath.swift         # 财务金额精确计算与四舍五入防溢出扩展
│   │   └── LedgerScope.swift        # 普通流水与跨账本转账的统一账本可见范围
│   ├── Features/                    # 业务功能模块
│   │   ├── Toolbox/                 # 工具箱首页：遍历注册表渲染，不硬编码工具
│   │   ├── Ledger/                  # 记账工具
│   │   │   ├── LedgerToolView.swift # 记账工具根容器与底部 TabBar
│   │   │   ├── Accounts/            # 资产首页、账户详情、账户创建与自定义排序
│   │   │   ├── Transactions/        # 记账录入器、金额键盘、交易编辑、元数据写前日志
│   │   │   ├── Statistics/          # 收支趋势、分类占比图表统计
│   │   │   ├── Recurring/           # 周期记账与定时规则引擎、系统本地通知
│   │   │   ├── QuickEntry/          # 快捷记账：App Intent、截图 OCR、动态选项
│   │   │   └── AIAssistant/         # AI 智能助手、共享模型配置、自然语言转记账
│   │   ├── Memories/                # 全球城市回忆、独立照片存储、RealityKit 地球
│   │   ├── Growth/                  # 独立成长经验库、摘要检索、引用对话与复盘
│   │   └── Settings/                # 系统设置、局域网同步配对、随手记导入
│   ├── Migration/                   # 外部数据导入与撤回
│   │   ├── SuishoujiImporter.swift  # 随手记表格导入（唯一的外部数据入口）
│   │   ├── ImportWithdrawal.swift   # 导入撤回保护
│   │   └── XLSXReader.swift         # xlsx 解析
│   ├── SharedGrowth/                # 主 app 与桌面组件共享的成长快照
│   └── Sync/                        # 局域网 Bonjour P2P 同步引擎与变更日志
│       ├── SyncEngine.swift         # 同步状态机与调度
│       ├── ChangeJournal.swift      # 本地增量操作日志 (Insert/Update/Delete)
│       └── SyncApplier.swift        # 变更合并与冲突决议
├── LoveToolWidget/                  # 桌面组件（改进自己）
├── LoveToolTests/  LoveToolUITests/  TestSupport/
├── docs/  scripts/
└── project.yml  AGENTS.md  README.md
```

工程根目录的 `scripts/` 提供开发与本机运维工具：

```
scripts/
├── auto_resign.sh                  # Personal Team 到期检测、自动签名、真机覆盖安装与结果校验
├── auto_resign.conf.example        # 机器相关配置模板（TEAM_ID / DEVICE_ID）；实际 conf 不入库
├── install_auto_resign.sh          # 安装/查看/卸载 macOS LaunchAgent 后台检查任务
├── build_memory_city_catalog.py    # 从 GeoNames 授权资料重建全球城市后备坐标资源
├── verify_growth_signing.py        # 桌面组件签名、App Group 与有效期校验
└── shortcuts/                      # 快捷指令生成器（.shortcut 是签名二进制，改标识后必须重新生成）
    ├── build_growth_shortcut.py    # 问问过去的我 / 成长快捷验收
    └── build_receipt_shortcut.py   # 双击自动记账
```

工程根目录的 `scripts/` 提供开发与本机运维工具：

```
scripts/
├── auto_resign.sh              # Personal Team 到期检测、自动签名、真机覆盖安装与结果校验
├── build_memory_city_catalog.py # 从 GeoNames 授权资料重建全球城市后备坐标资源
└── install_auto_resign.sh      # 安装/查看/卸载 macOS LaunchAgent 后台检查任务
```

---

## 三、 核心数据模型关系 (SwiftData)

应用底层采用类**双式记账**原则构建数据关系，确保流水账目与账户余额之间的数学守恒：

```mermaid
erDiagram
    Ledger ||--o{ LedgerEntry : contains
    Ledger ||--o{ Account : owns
    Ledger ||--o{ Category : defines

    Category ||--o{ Category : "parent / children"
    Category ||--o{ LedgerEntry : categorizes

    LedgerEntry ||--|{ LedgerPosting : composed_of
    Account ||--o{ LedgerPosting : impacts

    LedgerEntry ||--o{ Attachment : attaches
    LedgerEntry ||--o{ LedgerTag : labels
```

1. **[`Ledger`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerModels.swift)**：账本顶层容器，隔离不同账本的数据。
2. **[`Account`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerModels.swift)**：资金账户实体。
   - 属性：名称、分组（资金/信用/充值/理财/应收/应付）、余额、图标、货币、排序号 `sortOrder`。
   - 状态位：`isArchived`（归档隐藏）、`excludeFromTotal`（不计入总资产）、`noUsedToRecord`（记账时禁用）。
3. **[`Category`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerModels.swift)**：二级树状分类体系，支持父子级联、SF Symbols 原生图标与内置品牌 Logo。
4. **[`LedgerEntry`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerModels.swift)**：单笔交易业务实体，包含主金额、收支类型（支出/收入/转账/退款/调整）、发生时间、备注与来源标识；关联退款 ID、标签、报销状态及附件票据保存在 `TransactionMetadataStore` 独立文件元数据中（不新增 SwiftData 字段）。
5. **[`LedgerPosting`](file:///Users/yusir/my_project/love-tool/LoveTool/Core/Database/LedgerModels.swift)**：分录原子记录。一笔转账由两条分录组成（转出账户 `-amount`，转入账户 `+amount`），转账手续费单独生成支出分录，确保各账户余额严格受分录加总驱动。
6. **[`RecurringRule`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Recurring/RecurringModels.swift)**（Schema V4 新增）：周期记账规则实体，记录预定名称、金额、收支类型、分类、出入账户、执行周期（每天/每周/每月/每年）、执行时间（时:分）、起始与截止时间、上次执行时间戳（`lastExecutedAt`）、自动记账与系统日历通知开关。

---

## 四、 核心功能模块规格说明

### 4.1 账本与流水首页 (`Features/Ledger/`)
* **统一顶部导航与操作栏（像素级对齐资产页）**：
  - 第一行操作栏（Height 28pt）：左侧为切换账本按钮（`ledger_switch_button`），点击弹出多账本切换抽屉（`LedgerSwitcherSheet`）；右侧为搜索当月流水（`ledger_search_button`）与更多选项（`ledger_more_button`），通过首行 `.background` 挂载滚动监听偏好，避免在 `VStack` 内部产生异常间距；
  - 第二行标题栏（Height 38pt）：左侧大标题动态联动当前活跃账本名称（`ledger_title`，如“日常账本”、“家庭账本”，28pt Bold），右侧为个人设置头像（`ledger_avatar_button`，32×32pt）；
  - 顶部各元素在 X、Y 坐标轴与资产页保持 100% 像素级对齐，Tab 切换零跳动。
* **月度总览卡片与数据隔离**：展示选中月份的总支出、总收入与结余；普通流水只归属主账本，跨账本转账由 `LedgerScope` 根据两端 Posting 账户归属在两个账本中可见，但仍只保存一条 `LedgerEntry`。支持月份前后快捷切换与日历视图。`ActiveLedgerManager` 采用内存引用缓存，杜绝重复 Fetch 数据库。
* **按日流水预计算与高性能分组**：流水在 `TransactionRows` 初始化时一次性完成 `TransactionDayGroup` 预计算与日汇总格式化，并复用 `LedgerMonthProjection.summary` 避免重复月度汇总；滚动时 0 额外 CPU 排序开销，仅对每日末行应用底部圆角裁剪，行内无障碍标签复用已格式化金额文本。
* **Tab 懒挂载与视图隔离 (`LedgerToolView.swift`)**：账本/资产/统计三个 Tab 采用 `mountedTabs` 首次选中再挂载，首次挂载后常驻保留滚动与导航栈状态；`RootTabContent` 与 `BottomTabButton` 遵循 `Equatable` 隔离无关状态刷新。`LedgerMonthContent` 的 SwiftData `@Query` 配置 `relationshipKeyPathsForPrefetching = [\.postings]`；点击总支出卡片跳转的 `TransactionListView` 延迟构造，并在列表页使用 `navigationDestination(item:)` 替代每行预创建 `TransactionDetailView`。
* **多账本切换与管理优化 (`LedgerManagementViews.swift`)**：`LedgerSwitcherSheet` 月度收支汇总采用单次分组遍历，并统一按退款当月冲减支出（`expense -= refund`）；新建账本复制源流水数使用 `fetchCount` 不加载实体数组；`LedgerManagementView` 通过 `LedgerVisibleCountCache` 复用 `LedgerScope.visibleEntryCounts(...)` 在 `allEntries` 变化时单次遍历算出全部账本计数。
* **退款统计与支出明细一致性**：`LedgerMath`、`GlobalSearchView`、`AIBatchTransactionCardView`、`LedgerSwitcherSheet` 与 `StatisticsView` 统一按退款当月冲减支出（不截断为 0）；首页「总支出」卡片打开的 `TransactionListView` 一并纳入 `.refund` 冲减流水并展示净支出合计。
* **交互、手势与弹窗提升**：
  - 流水项支持左滑快捷操作（复制、退款、删除）。
  - 点击流水项展开全功能详情与编辑页。
  - 模态修饰符（Sheet / ConfirmationDialog / Alert）统一提升至外层容器集中管理，行组件纯轻量化。
  - 滚动列表与全局状态解耦，右下角悬浮按钮常驻展示，保障 120Hz 极限流畅滑动。
* **当月即时搜索**：首页右上方放大镜入口（不做输入防抖）。当前月份和账本筛选交给首页查询，`LedgerMonthSearchCache` 缓存当月每笔流水的搜索文本与金额字符串，键覆盖流水 ID 顺序、`updatedAt` 及关联账户名，账户改名或流水编辑后立即失效重建，严格保持与 `LedgerMonthSearch` 一致的 `localizedCaseInsensitiveContains` / `Double` / `Int64` 匹配语义。

#### 记账性能基线

* `PerformanceTrace` 通过 Instruments Points of Interest 标记切换月份、切换 Tab、账户详情分组、管理页计数、月内搜索、交易保存、目录刷新、周期补跑和 AI 查询。UI 切换区间结束于对应 SwiftUI 回调，用于定位界面更新路径。
* `TestSupport/LedgerPerformanceFixture.swift` 在独立临时 SwiftData 库生成 3 个账本、40 个多币种账户、486 个标准分类和二级分类、24 个月共 6,135 笔流水。选定月有 500 笔流水，另有一个累积超过 2,000 条分录的账户。金额与备注仅用合成样本，实体 UUID 每次测试重新生成。
* `LedgerPerformanceBaselineTests` 调用界面和业务使用的同一实现。每项预热一次，再按单调时钟采样 20 次，输出 `[PERF_BASELINE]` 中位数和最近秩 p95（包含 13 项基线指标及 `CatalogRefreshAccountBalances`、`MonthSearchCached.hit` / `miss`、`AccountDetailUpdateSections500` 新增真实新路径指标）。分组、当月汇总、搜索和账本计数以已加载流水为输入。保存计入 SwiftData 落盘和元数据写入。目录及 AI 调用计入内部查询，AI 路径只执行本地逻辑。
* 行为护栏覆盖元数据与日志重放、冷／热退款索引、按日分组与跨账本可见性、银行分组与图标优先级、月内文本与金额匹配、历史无归属流水及周期规则补跑。XCUITest 用独立模拟器合成数据抓取首页、资产、统计和交易编辑器的 PNG 附件。
* 按日投影复用已降序的输入，乱序时稳定排序。同日与整月汇总在分组时累计。账本可见计数提供单次遍历及按需查询接口，跨账本转账按真实分录关系增计。分类符号和银行、账户类型图标查找复用进程内目录。

### 4.2 全局流水搜索 (`Features/Ledger/GlobalSearchView.swift`)
* 并发搜索等待同一个索引构建任务。构建期间收到失效通知时，以新数据重建后再读取结果。索引完成且搜索框已有内容时会立即刷新当前查询。
* **跨账本跨月份检索**：突破当前视图月份限制，全库检索历史所有流水。
* **多维过滤**：支持「全部 / 支出 / 收入 / 转账 / 退款」类型胶囊筛选。
* **搜索范围**：支持分类名、备注关键字、账户名、精确或模糊金额匹配。

### 4.3 极速记账与交易编辑器 (`Features/Ledger/Transactions/`)
* **多模式录入与 0 元记账**：
  - 支持支出（Expense）、收入（Income）、转账（Transfer）、关联退款（Refund）；
  - **零元金额流水支持**：放宽金额校验限制（`minorUnits >= 0`），原生支持保存 0 元交易（0元购、赠品打卡、无费转账）；转账在 0 元时自动健全分录匹配机制，确保转出转入账户分录均完整保留。
* **内置 4×4 黄金大键位算式键盘 ([`TransactionEditorView.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Transactions/TransactionEditorView.swift))**：
  - **黄金 4×4 经典对称排布**：单键宽度高达 88~98pt，全量按键（数字与运算符）统一采用高品质白底立体圆角气泡卡片，无常驻边框强调，依靠 `.tactile` 物理弹簧微动触感提供按压反馈；
  - **高频独立，低频合一**：高频加减运算符 `+` 和 `-` 独占实体按键（100% 单击直达）；低频乘除运算符采用 `× ÷` 二合一按键（单击乘法，再击无缝切除法）；
  - **编辑状态“即打即改”全量覆盖与一键清空**：
    - 进入已保存流水编辑时，金额框保持极简透明原貌（无额外高亮底色干扰），右侧显示独立清空按钮 `xmark.circle.fill`；
    - 用户敲击任意数字按键或小数点时，立即全量替换覆盖既有旧金额，无需手动多次退格；
    - 单击退格键 `⌫` 或轻点右侧叉号按钮可瞬间一键清空为 0；
    - 键入运算符则自动将当前金额作为算式左操作数并平滑开始连续计算；
  - **完整负数支持**：初始点击 `-` 或已有金额长按 `-` 即可切换正负号，输入并保存 `-3.00` 等负数（支持退款、冲账、抵扣等财务场景）；
  - **长按退格震动清空**：彻底移除冗余的 `C` 键，退格键 `⌫` 支持单击逐位回退、算式逐层恢复（操作数删空后回退上一个操作符并恢复前序数字），长按 0.4s 触发触觉马达震动并一键清空全部输入与算式；
  - **公式轨迹与主金额实时累计汇总**：上方公式栏仅在点击运算符进入算术运算时显示，完整保留未折算公式轨迹（如 `3 + 3 + 3`）；主金额区实时动态汇总当前已录入表达式的计算结果（如输入 `3 + 3` 即时显示 `6`），兼顾录入清晰度与计算即时性；
  - **动态「等号 / 完成」流转**：算式录入期间右下角按键智能切换为大号 **`=`** 等号键（28pt Bold），点击 `=` 后一键收起公式行并锁定最终金额；按键平滑切回 **`完成`** 按钮（22pt Bold）；未按等号直接保存亦具备自动兜底结算能力。
* **二级分类智能展开**：一级分类若存在子分类，右下角带有 `…` 标记；长按或点击平滑弹出子分类抽屉。
* **财务级扩展属性**：
  - **报销**：支持标记待报销状态与已报销核销。
  - **优惠**：记录立减优惠金额，实际支出自动抵扣。
  - **手续费**：转账时单独录入手续费，仅扣转出方账户。
  - **附件票据**：支持选择本地相册图片，自动转存 App 沙盒并生成缩略图。
  - **标签体系**：支持多标签绑定与搜索选择。
* **附件、输入响应与保存链路优化**：
  - 备注状态抽入独立 `@Observable` `TransactionNoteDraft`，金额展示行抽为独立 `TransactionAmountDisplayRow`，算式键盘动作键抽为独立 `TransactionKeyboardActionKey`，使敲字与按键输入仅局部刷新对应子视图，不重建编辑器头部、分类网格与快捷操作区；
  - 分类网格顶部单次求值选中分类与账本 ID，子分类抽屉直接复用快照图标，分类设置以当前账本为查询范围，按所选一级和父来源键管理二级，标签弹窗在 `onAppear` 缓存 `availableTags()`；
  - 照片导入的 `stageImage` 解码重编码移入 `Task.detached`，`TransactionAttachmentImage` 采用 `NSCache` + ImageIO 下采样缩略图（`105pt × scale × 2`）；
  - 保存成功后移除冗余的 `TransactionMetadataStore.load`，关闭编辑器后在下一轮主线程 runloop 调用 `catalog.refreshAccountBalances(affectedIDs:in:)`，彻底摘除保存热路径上的全量目录同步重载。
* **写入层账本边界**：`TransactionWriter.save` 以来源账户账本作为流水主账本；支出、收入、调整不能携带其他账本账户，转账允许两端账户属于不同账本但要求币种一致。该校验位于统一写入层，覆盖 UI、AI、快捷记账等调用路径。

* **账单与文件元数据一致性（2026-09-30）**：`TransactionWriter.save(metadata:)` 统一保存账单与标签、报销信息、附件、退款关联。`TransactionMetadataJournal` 在 `LedgerMetadata/WriteIntents/<entry UUID>.json` 原子写入意图并复制临时附件，然后才构建新流水、修改分录和余额；账单 `updatedAt` 是文件意图的数据库提交标记。数据库提交成功后补写 `Records` 并清理意图；进程中断后在容器建立后、业务引导与同步开始前重放。未提交意图只删除新复制附件，保留旧元数据；已提交意图即使遇到文件写入失败也保留，读取层和退款索引可读取已确认的待恢复内容，避免用户重试重复入账或超额退款。删除流水使用同一日志机制清理元数据及旧版集中 JSON 记录。本机制保证本机可恢复性，尚未扩展局域网元数据同步协议。
* **数据库失败与广播边界**：数据库保存失败时回滚流水、分录及 ChangeEvent，并显式恢复 SwiftData 观察对象的金额与逆向关系；统一写入层在 `context.save()` 成功后才广播同步事件。单元测试注入磁盘失败，覆盖新建、编辑、删除、隐藏和下一次保存不会重新插入失效分录的边界。
* **元数据与退款索引**：新建空元数据交易直接提交数据库，编辑清空元数据仍落空记录以覆盖导入回退。写前意图保留暂存附件路径，数据库提交后清理暂存。旧集中 JSON 及单笔记录的命中和缺失均可缓存，写入和撤销意图会同步更新或清除缓存。退款校验在索引就绪后执行，索引构建与元数据写入串行，退款关联变化按记录更新并通知。导入标签回退使用设备本地的 `LedgerMetadata/imported-tag-map.json`，标签选择列表来自设备本地 `tags.json`。
* **启动数据库维护**：`PersistentStoreIntegrityRepair` 在 `ModelContainer` 创建前完成旧 SQLite 维护，不再与已打开的 SwiftData 容器同时写库。先检查所需表/列，较旧结构交给正常 Schema 迁移及托管上下文修复；符合结构的数据库先通过 SQLite Backup API 备份（包含已提交 WAL 页）到 `Application Support/IntegrityBackups/`，备份成功后才执行事务修复。备份长期保留，修复失败回滚且不写完成标记。Schema 仍为 V4；历史版本模型独立冻结是后续工作。

#### 分类图标与管理

* **资产口径**：主 App 有 155 个分类图标键，均有散装 PNG，153 键在资产目录中也有同像素副本。8 组同像素别名在选择器各显示一次，13 个场景合计 145 幅独立图形。13 幅新图统一用 96×96 透明底和 `#434957` 圆角线稿。所有别名仍可渲染和搜索，旧适配数据保留 159 个名称与 219 条来源路径。
* **图标协议**：SwiftData V4 的 `LedgerCategory.systemSymbol` 保存 `asset:<稳定键>` 或 `sf:<符号名>`。显式值优先。无前缀数据沿用旧来源键、旧中文名、旧系统符号的回退顺序。图标素材按模板着色，缺资源使用收支通用符号。交易目录用账本和来源键读取分类当前图标，归档分类也参与历史账单渲染。全局搜索复用同一身份优先级，旧流水缺来源键时只尝试账本内唯一同向名称。
* **用户编辑**：从记账分类设置进入一级管理页，可新增、编辑一级或二级，修改现有项保留实体与父关系。共享图标选择器可以按场景切换、搜索中文名与俗称，显示选中预览和勾选态。保存后同步刷新目录与全局搜索。账本流水、账户分录、AI 卡片和快捷记账复用同一渲染组件。记一笔的二级抽屉可直接选所属一级分类，超过两行时打开全高抽屉。
* **快捷与周期**：OCR 用新分类名称，明确的旧名称由别名提供兼容。周期规则按来源键选取分类，同名子类可按各自父路径和 ID 保持区分。

### 4.4 资产与多账户管理 (`Features/Accounts/`)
* **统一顶部导航与操作栏（像素级对齐账本页）**：
  - 第一行操作栏（Height 28pt）：左侧为添加账户按钮（`assets_add_button`），右侧为全局搜索（`assets_search_button`）与账户排序管理（`assets_more_button`）；
  - 第二行标题栏（Height 38pt）：左侧大标题“资产”（`assets_title`，28pt Bold），右侧为个人设置头像（`assets_avatar_button`，32×32pt）；
  - 与账本首页共享相同的全局安全边距（`padding.horizontal: 16`, `padding.top: 6`），确保 Tab 切换平滑无位移。
* **净资产实时计算**：只汇总当前活跃账本的「资产账户 - 负债账户」，已标记 `excludeFromTotal` 的账户（如保证金、暂管款等）不计入净资产，不跨账本混算。
* **借贷资产看板（总借入与总借出）**：
  - 资产首页顶部净资产卡片正下方真实呈现借贷资产看板：
    - 「总借入」（`BorrowCard`）：实时动态聚合当前活跃账本下所有 `.payable`（应付账户）的欠款总额；
    - 「总借出」（`BorrowCard`）：实时动态聚合当前活跃账本下所有 `.receivable`（应收账户）的待收总额；
    - 彻底废除固定显示 `¥0.00` 的静态伪实现，与账户实际财务数据动态守恒。
* **账户期初余额透明化与无感历史校准**：
  - 在「调整余额」抽屉及「修改账户」页面中，对包含非零期初余额的账户显式透出「含期初余额 ¥xx.xx」，让用户直观掌握账户当前余额由“期初余额 + 历史流水累加”构成的财务本质；
  - **启动保护边界**：启动阶段只执行通用结构完整性和派生数据维护，不按特定账户名称修改期初余额或账本归属；个人一次性修复已移除。
* **账户分组支持**：资金账户、信用账户、充值账户、理财账户、应收账户、应付账户。
* **账户创建与类型选择 ([`AccountCreationFlowView.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Accounts/AccountCreationFlowView.swift))**：
  - 提供全量分组（资金/信用/充值/理财/应收/应付）与各账户类型的多级选择流，包含官方/品牌真实 Logo 图标；
  - 引入原生 `.searchable` 实时搜索框与 `NavigationLink(value:)` 原生栈式流转，支持在数十种账户类型中即打即搜并无感流转，彻底解决多层层级查找与键盘事件冲突；
  - 储蓄卡与信用卡支持进入银行二级选择流（常用银行置顶与 A-Z 索引）。
* **账户修改与类型更换 ([`AccountsView.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Accounts/AccountsView.swift))**：
  - 修改账户时点击账户分类，统一复用 `AccountTypeSelectionSheet`，呈现与新增账户一致的高保真 Logo 图标与层级选择；
  - 选中新类型后自动更新账户分组 `group`、类别 `kind`、类型名 `typeName`、图标符号 `systemSymbol` 与主题色 `colorHex`，并为当前选中项提供对勾高亮，保存后实时同步资产大盘与流水详情。
* **账户自定义排序 ([`AccountSortView.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Accounts/AccountSortView.swift))**：
  - 支持组内上下拖拽修改单账户在资产页的展示次序（持久化至 `sortOrder`），每帧单次 `Dictionary(grouping:by: \.group)` 分组渲染。
  - 支持分组间的层级次序调整（持久化至 `UserDefaults`）。
* **账户流水高性能渲染、分层虚拟化与数据记忆化 ([`AccountsView.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/Accounts/AccountsView.swift))**：
  - **资产卡片值传递同步与静态配色**：`AccountsView` 一次性汇总各账户余额并以值类型 `[Int64]` 传入 `AccountGroupSection`，保障后台 `ModelContext` 写库合并后分组余额与单行余额即时刷新；行视图字面量 `Color(hex:)` 提为静态常量；调整余额路径改用作用域 `Posting` 条件查询求和（已确认分录口径）。
  - **消除嵌套 LazyVStack 布局颠簸**：外层 `AccountPostingsSection` 使用 `LazyVStack(spacing: 16)` 负责月度卡片级别的动态视口虚拟化，卡片内部展开流水使用确定高度的 `VStack(spacing: 0)`，彻底根除内嵌 Lazy 容器在滑动时内部子视图出入视口导致卡片高度动态抖动引发的父级频繁重排；
  - **分录关系预取、批量转账路由与全字段安全缓存**：`AccountPostingsSection` 的 500 条分录查询配置 `relationshipKeyPathsForPrefetching = [\Posting.entry]`；`AccountPostingsSectionBuilder` 批量拉取转账对手方分录与 `accountID → name` 字典（保留 `accountIdentifier == nil` 回退）；`itemCache` 以完整 `CacheSignature`（含 `entry.updatedAt`、`refundedMinor`、`balanceMinor`、`categoryName`、`note`、转账路线、`discountMinor`、`originalAmountMinor`、`amountMinor`、`currencyCode`）校验命中，每次构建同时清理已删除或不可见的 posting ID；`AccountDetailView` 的 `aiSession` 改为首次点击 AI 按钮时懒初始化。
  - **侧滑操作视图惰性实例化（剪枝 75% 视图节点）**：`SwipeRevealRow`（`AppTheme.swift`）在静止闭合态（`offset == 0 && !isDragging`）时渲染纯占位 `Color.clear`，仅在左滑开始或展开态时才挂载复制/退款/删除等按键节点，单行常驻视图树节点减少 75% 以上；
  - **默认展开全部历史月份与平滑静默预加载**：最近两个月份卡片默认展开，首屏即时加载 500 条流水，滚动至倒数第二个月份卡片时静默预加载下 500 条，配合底部轻量指示，提供 120Hz 满帧无限连贯滚动体验；
  - **行级模态修饰符集中提升**：复制/退款/删除确认等弹窗统一提升至 `AccountPostingsSection` 容器，单行流水彻底瘦身为纯轻量渲染。

### 4.4b 快捷记账入口与极速面板 (`Features/QuickEntry/`)
* 快捷记账在冷打开时准备账本和交易目录，再选择默认账户及分类。截图识别可与账本准备重叠，选定账户和分类按实体标识查询。`QuickEntrySheet` 拆分为 `AmountHeader`（独立观察 `QuickEntryAmountDraft`）、`AccountChipRow`、`CategoryChipRow` 与不读取金额状态的 `Keypad`，按键输入不再重算账户筛选与分类列表；取消关闭时不刷新目录，确认保存后仅按受影响账户调用 `catalog.refreshAccountBalances`。
* **多触发通道极速唤起**：
  - **双击手机背板（Back Tap）**：设置页分享包内已签名的「双击自动记账.shortcut」，用户在系统界面确认添加并将其绑定至「轻点背面」。个人快捷指令不能由 App 静默安装。该快捷指令先调用系统截图操作，再将截图作为参数传入 `RecognizeReceiptIntent`，不依赖局域网地址；原有自动可用的 `AppShortcutsProvider` 动作继续保留。
  - **长按 App 图标 Home Screen Quick Actions**：`Info.plist` 中注册 `UIApplicationShortcutItems`，提供「快速记一笔」快捷入口。
  - **Siri 语音唤起**：通过 `AppShortcutsProvider`（`LedgerShortcuts`）注册 NLU 训练短语（"用喵喵记账快速记一笔"等），Siri 可直接触发。
  - **URL Scheme 深链**：注册 `lovetool://quick-entry`，供 Widget、快捷指令、其他 App 调用。
* **QuickEntryRouter（路由控制器）**：`@Observable @MainActor` 单例，持有 `showQuickEntry` 布尔状态，所有触发通道统一汇聚到 `trigger()` → SwiftUI `.sheet` 绑定自动弹出面板。
* **QuickEntrySheet（快捷记账面板）**：
  - 全屏 `.sheet` 弹出，顶部大字金额显示（实时跟随键盘输入变化），内置 4×4 自定义数字键盘（1-9/0/00/./C/delete/确认），无需调起系统键盘。
  - 中部横滑选择器：支出/收入切换 + 账户胶囊选择 + 分类图标选择（自动加载当前账本的分类体系）。
  - 底部备注输入区。确认入账后显示成功动效反馈，0.6s 后自动关闭。
  - **金额财务严谨性与 0 元记账**：完全废除 `Double` 浮点数解析与乘算，全面统一采用 `MoneyValue.minorUnits(from: amountString, allowsNegative: false)` 进行定点数分值转换；严格支持 `>= 0` 的零元流水入账；配备保存校验失败提示 Alert 与警告触觉马达反馈（`UINotificationFeedbackGenerator`）。
  - **数据管线**：构建 `TransactionDraft` → `TransactionWriter.save()` 原子写入，完全复用现有双式记账管线，零 Schema 变更。
* **截图记账交互（`RecognizeReceiptIntent`）**：`openAppWhenRun=false`，在快捷指令系统界面依次确认金额、选择账户、选择账户所属账本的支出分类、输入备注、核对卡片并最终确认；取消时不写入。备注使用系统文本输入和键盘听写。快捷指令向意图传递当前时间，流水时间不另设选择控件；直接调用动作时以意图启动时间兜底。金额使用整数分传入 `TransactionDraft`，最终仍由 `TransactionWriter` 保存。
* **金额识别（`ReceiptParser`）**：Vision 本地 OCR 保留多个金额候选；实付、支付、扣款标签，支付成功位置和金额字号提高排序分；原价、优惠、余额、积分、退款等降低或排除。首项标记推荐，用户可改选；无候选时提供手动金额入口。手动输入在转换整数分前规范化中文键盘输入的「。」与全角「．」。
* **动态账户与分类（`QuickReceiptOptions`）**：设置页默认账本独立保存于 `UserDefaults`，不修改 SwiftData Schema。未指定时列出各可用账本账户并标记账本；指定时只列出该账本账户。付款方式 OCR 仅调整账户顺序，不代替用户选择。分类仅列所选账户账本的非归档支出分类；默认账本删除或归档时偏好自动清空。

### 4.5 AI 智能助手与自然语言记账 (`Features/AIAssistant/`)
* 流水查询在存储层缩小日期、状态及账本范围，跨账本转账复用真实分录范围判断。无文本过滤时用计数查询求总数，并只加载返回窗口。`systemPrompt` 将 `LedgerCategory` 查询收窄到当前活跃账本并保留已归档父分类的完整 `categoryPath`；`rankAccountsByUsage` 直接在最近 100 条 `LedgerEntry` 查询上无条件预取 `[\.postings]` 遍历分录排序。
* **流式对话视图隔离 (`AIAssistantView.swift`)**：拆分为只观察 `entries`/`statusText` 的 `AIMessageListView` 与只观察 `draftText`/`isStreaming`/`voice` 的 `AIInputBarView`，打字不再重绘消息列表；`AIMarkdownText` 按行拆分为 `Equatable` 的 `AIMarkdownLineView` / `AIMarkdownCodeBlockView`，流式增量仅重绘末尾增长行；聊天根视图在 `@State` 缓存账户与分类名称集合供 `detectClarificationKind` 使用，避免每次输入或流式刷新查库。
* **会话式交互与灵动 Prompt 胶囊**：
  - 在 App 内随时唤起 AI 记账助理，支持文本对话与语音输入。
  - 欢迎空状态提供 4 组卡片式快捷 Prompt 胶囊（餐饮/交通/查询/改账），配备轻量触觉反馈（`HapticFeedback.tap()`），轻点直发，降低新用户首次录入阻力。
* **主动中止（Stop Generation）机制**：
  - 会话在流式响应与工具执行期间，输入栏操作按键自适应切换为醒目的红色中止按键（`stop.circle.fill`）；
  - 点击立即取消底层 `Task` 并切断字节流读取，保留当前已生成的局部信息或友好展示「已停止生成」，杜绝用户误操作或冗长输出时的等待困扰。
* **流式思考摘要与自动折叠（Thinking Process Streaming & Auto-collapse）**：
  - [`AILLMClient.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AILLMClient.swift) 深度支持现代推理模型（DeepSeek-R1、硅基流动等）的 `reasoning_content`/`reasoning` 字段及 `<think>...</think>` 标签；
  - 思考阶段实时流式呈现意向摘要（如「正在分析交易要素…」），不冗余铺陈数百行复杂思维链；
  - 正文或交易卡片生成时，思考卡片平滑自动折叠为紧凑胶囊（「已完成思考 ▾」），兼顾极简视觉体验与按需可展开查验。
* **内存驻留多会话管理（In-Memory Multi-Session）**：
  - 引入 [`AIAssistantConversationManager.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIAssistantConversationManager.swift)，统一维护本次生命周期内的会话池；
  - 严格内存驻留，不持久化到磁盘与数据库，App 杀进程即销毁；
  - 导航栏左侧常驻会话菜单（`ai-history-menu`），支持一键「新建会话」、在多条历史对话之间穿梭切换（保留各会话独立上下文与卡片）以及「删除当前会话」；
  - 用户首条记账指令将自动提取前 14 字符作为该对话标题。
* **智能 Tool-Calling 与备注主动提炼**：
  - LLM 结构化输出后，通过 [`AILedgerToolExecutor.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AILedgerToolExecutor.swift) 自动调用原生数据层完成记账并返回确认卡片；
  - **备注主动提炼规则**：在工具参数约束与 System Prompt 中深度固化「备注提炼原则」，用户提及具体生活场景（如“今天花费的生活费”、“公司楼下咖啡”、“给妈妈买衣服”）时，模型主动提炼并填充 `note` 字段，杜绝信息丢失；
  - 支持多轮上下文交互，具备失败工具重试与数据回滚机制。
* **高保真金融交易卡片与原地轻量微调（In-place Micro-Adjustments）**：
  - 交易卡片（[`AITransactionCardView`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIAssistantView.swift)）遵循 `maxWidth: 320` 弹性自适应布局，主金额对齐 [`MoneyValue.formatted`](file:///Users/yusir/my_project/love-tool/LoveTool/Domain/LedgerMath.swift) 金融字号（28pt `DINAlternate-Bold`），内联嵌入真实分类图标 `TransactionCategoryIconView`；
  - **分类原地微调**：点击分类胶囊原地呼出级联/常用分类 `Menu`，点击即刻更新持久化实体并刷新卡片，告别全屏跳转；
  - **账户原地微调**：点击账户胶囊弹出可选资金账户 `Menu`，切换后通过 `TransactionWriter.save` 严格触发双式记账分录回滚与重算，确保资产大盘与各账户余额守恒；
  - 保留“编辑”（唤起全功能编辑器）与“撤销”（物理回滚）能力，外部全量编辑器关闭时自动触发卡片双向同步（`session.refreshCard`）。
* **会话配置动态热重载**：
  - 每次唤起会话自动重载最新活跃 Profile 配置（`session.reloadConfiguration`），设置项修改即时生效。
* **智能缺槽反问、高频使用排序与“更多”快捷选择器（Interactive Clarification Chips & Escape Hatch）**：
  - 当记账要素缺失或意图存在歧义时，LLM 结构化调用 `ask_clarification(question:options:)` 工具发起追问；
  - **高频常用智能排序（LRU & Frequency Ranking）**：[`AIOptionExtractor`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIAssistantModels.swift) 动态统计近 100 笔流水，综合使用频次与最近使用时序对用户账户与分类进行加权排序，保证优先推荐用户最常用的主力渠道（如微信零钱、主力信用卡、支付宝），并同步注入 LLM 的 System Prompt；
  - **横向快捷选项胶囊**：消息气泡下方自适应渲染横向滚动胶囊组，轻触带 `HapticFeedback.selection()` 震动反馈并一键填槽发送；
  - **“更多账户 ▾ / 更多分类 ▾” 原地逃生舱**：内置 `AIClarificationKind` 意图判定引擎，在胶囊末尾自适应渲染原生 `Menu`。当候选未命中时，用户轻点就地展开所有账户（按类型分组）或分类（支持级联子分类），点击即发送，实现 100% 覆盖率与全流程免打字闭环。
* **多笔流水批量录入聚合折叠卡片（Batch Transaction Deck）**：
  - 单次多笔交易录入时，模型连续调用 `create_transaction`，会话层自动将多笔（≥2笔）交易收纳聚合为一张 [`AIBatchTransactionCardView`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIAssistantView.swift)；
  - 汇总栏实时展示笔数及严格基于 [`LedgerMath`](file:///Users/yusir/my_project/love-tool/LoveTool/Domain/LedgerMath.swift) 计算的总支出与总收入；
  - 默认展示前 2 笔高保真交易条目，支持一键平滑展开全部或收起，单笔交易支持点击呼起全功能修改抽屉；
  - 底部集成「全部撤销」/「全部恢复」一键原子级物理回滚与反向重建，保障批量录入整洁度与防误触能力。
* **防断流语音流式识别（Pause-Resistant Voice Input）**：
  - 基于 iOS 原生语音框架（`SFSpeechRecognizer`）与音频引擎（`AVAudioEngine`）；
  - 针对 iOS 端侧识别模型在说话停顿 1~2 秒时清空内部 buffer 的特性，通过 [`AIVoiceInputController.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIVoiceInputController.swift) 采用 `committedTranscript` 与 `lastIncomingSegment` 双层缓冲机制，结合前缀延续与同音纠错算法（`isContinuation`），彻底解决停顿时前序已识别内容被覆盖冲掉的痛点，支持任意停顿无损连续记账。
* **会话历史安全截断（Turn-Safe History Truncation）**：
  - [`AIAssistantSession.swift`](file:///Users/yusir/my_project/love-tool/LoveTool/Features/AIAssistant/AIAssistantSession.swift) 内置 `trimHistory` 引擎，以 `user` 角色作为合法切分锚点；
  - 严格保持 `assistant(tool_calls)` 与紧随其后的 `tool(result)` 成对完整，自动过滤游离的头部 `tool` 消息，防止大模型端点报 HTTP 400 Bad Request 错误。
* **流式分片缓冲解析（ThinkTagStreamParser）**：
  - 针对大模型 SSE 流式输出中的 `<think>` 与 `</think>` 标签，引入滑动字符缓冲状态机；
  - 能够安全跨数据包边界拼接并识别被拆分的标签（如 `<thi` + `nk>`），杜绝思考链泄露至正文对话流。

### 4.6 局域网 P2P 数据同步 (`Sync/`)
* **零云端、零服务器依赖**：基于 Apple Bonjour / Network.framework，在同一局域网内自动发现配对设备。
* **增量变更日志（ChangeJournal）**：每次本地模型增删改均生成单调递增时序的 Log，同步时仅传输差异变更。针对全局广播监听链 `localHandlers` 采用 `NSLock` 保护注册（`addLocalHandler`）与分发（`notifyLocalHandlers`），在通知分发时释放互斥锁避免重入死锁，消除多线程数据导入、后台补偿任务与主线程注册间的数据竞态。
* **冲突解决（SyncApplier）**：基于最后修改时间戳（LWW）与幂等保证进行合并，保障多端账目一致。
* **独占数据迁移保护**：`SyncEngine.beginExclusiveDataMigration()` 会停止发现、广播和现有传输，等待正在进行的回填/写入结束；迁移期间拒绝远端写入与冲突处理，结束后恢复自动同步，避免账本拆分与同步并发改库。

### 4.7 历史数据导入与兼容 (`Migration/`)
* 通用历史归档导入支持数据清洗、幂等去重与完整性校验；不以个人设备的账户或流水数量作为程序常量。
* **个人迁移退役**：已移除固定账户映射、真实数量预期和一次性拆分设置入口。现有数据库中的账本关系不作逆迁移；通用多账本与转账边界继续工作。
* **无 Schema 变更**：拆分复用现有 V4 模型。跨账本转账不增加对方账本字段，而由 `LedgerScope` 从 Posting 账户所属账本动态推导；迁移和预演均在后台独立 `ModelContext` 中执行。
* **旧结构兼容**：已完成的结构变化保留在现有数据库中；导入收据的历史保护标记仍阻止不安全的批次整体撤回。私人设备快照和操作细节只在仓库之外保存。

### 4.8 周期记账与定时任务引擎 (`Features/Recurring/`)
* 自动补记提前算出全部启用且自动入账规则的 `dueDates`，合并为**一次**联合 `occurrenceCandidates` 查询（并预取 `[\.postings]`），复用一批 live `LedgerEntry` 与账户模型；认领旧流水前重验 `sourceIdentifier == nil` 确保旧流水仅领用一次，账户不可用时按原顺序抛出 `unavailableAccount` 停止后续规则。每期仍独立提交游标、流水、分录及同步事件，保持原有回滚粒度。
* **自动补记**：冷启动引导完成后、回到前台和进入规则列表时，由主 actor 串行调用 `RecurringRuleEngine.catchUp`；仅自动入账规则补齐到期流水。复用 `TransactionWriter`，流水时间取计划发生时间，规则执行游标、分录、余额和 ChangeEvent 同一数据库提交。引擎支持日/周/月/年日期计算，每月 31 日会截断至当月最后一天。
* **非自动确认闭环（2026-09-30）**：关闭自动入账的规则不再由 catch-up 推进 `lastExecutedAt`。列表顶部展示各规则最早到期的一笔及剩余数量，用户核对金额、账户、分类、时间、备注后逐笔确认；取消不写库、不改余额或游标。确认第一笔后显示下一笔；重新启动保留待确认状态。一次性按规则 UUID 修复旧版本已推进但未写流水的手动游标，仅恢复为待确认，绝不自动扣款；确认后人为删除的流水不会再次恢复。
* **防重与账户归属**：新流水使用 `recurring:<rule UUID>:<计划时间秒数>` 来源标识，隔离同名同金额规则。旧自动流水兼容匹配精确计划时间、金额、类型、备注和来源账户。按账户 UUID 匹配；仅旧规则缺失 UUID 时允许在规则账本内按唯一名称回退。失效/归档账户或账本拒绝执行，错误时保留游标。
* **规则编辑**：新建/编辑/启停/删除规则；账户使用 UUID 选择并展示所属账本，分类跟随账户账本，编辑时保留有效的原分类。支出/收入使用整数分解析，支持中文数字键盘小数点；键盘工具栏提供「完成」。编辑按钮与启用开关独立，避免嵌套控件冲突；编辑弹窗用携带规则的 item 驱动，避免首次编辑错误打开空白新建表单。规则币种跟随所选账户。
* **本地通知与路由**：`RecurringNotificationScheduler` 注册系统日历提醒；文案分别提示自动规则「打开 App 后按计划入账」和手动规则「待确认」，不再把通知到达误称为入账成功。`RecurringNotificationRouter` 接收带 `ruleID` 的通知点击，并打开周期记账列表。通知负责提醒，实际写库仍需 App 运行。年度日期自定义编辑、每月月底/间隔天数的通知排程边界仍需后续完善。
* **入口与验证**：首页更多菜单、设置页和通知点击进入列表；`RecurringRuleUITests` 覆盖新建手动规则、编辑分类保留、确认取消、逐笔入账、重启及账户余额/两笔历史流水核对，并保留实际运行截图。

### 4.9 偏好设置与非商业化纯净架构 (`Features/Settings/`)
* **非商业化定位与纯粹体验**：
  - 应用坚持本地持久化、无自建后端、无商业化原则（AI 与地图功能按需联网），不设立付费会员、增值特权或付费订阅；
  - 彻底移除任何「会员超值购买」等商业化入口与「普通用户/VIP」分级标签，消除商业暗示；
* **设置项与能力架构**：
  - 整合个人信息、iCost 数据迁移校验收据、局域网增量同步控制；
  - 提供「智能记账」（AI 模型与端侧语音参数配置）与「周期记账」（固定流水规则引擎）专属入口；
  - 「账单导入」已接入随手记 Excel 导入，最近导入收据按实际来源显示；保留密码保护、备份恢复、外观与账单导出等后续功能规划槽位。

### 4.10 随手记 Excel 导入 (`Migration/`、`Features/Settings/SuishoujiImportView.swift`)
* **完整流程**：设置 → 账单导入 → 系统文件选择器选择 `.xlsx` → 查看文件统计与逐笔流水 → 选择目标账本 → 逐个核对账户名称、分组、期初余额、净变动、导入后余额 → 二次确认 → 完成页。支持重新选择、取消与错误提示，未完成核对时禁用导入。
* **本地解析**：`XLSXReader.swift` 使用系统 zlib 和 XMLParser 在内存读取 ZIP/OOXML，支持 stored/deflate、sharedStrings、inlineStr、稀疏列与 workbook relationship 路由；校验 CRC、目录与边界，禁止外部 XML 实体、加密/分卷文件，限制输入 30 MB、解压总量 120 MB。
* **格式范围**：`SuishoujiParser` 通过中文列名解析支出、收入、转账、退款、余额变更、负债变更、债权变更 7 类交易，当前仅支持 CNY 和 `yyyy-MM-dd HH:mm:ss` 日期（中国标准时间）；退款/变更类型优先读 `账户1`，缺省回退 `支出账户`/`收入账户`。空白行忽略，未知非空工作表、未知类型、缺列、异常金额/日期/账户等按工作表和行号报告并阻止整批导入（启用按记账人归集待核对账户策略时允许历史缺失账户）；公式及错误单元格不能充当有效字段。单次最多 10 万条。
* **金额语义**：Decimal + MoneyValue 转换整数分；文本金额输入兼容半角句点 `.`、中文句号 `。` 与全角句点 `．`，仅容忍 Excel 数字表示中的极小尾差（例如 17.670000000000002），不接受实际超过两位的小数。支出减少账户余额、收入增加余额，保留零金额与负数冲销。退款表金额取相反数（包括正金额冲销退款），写入 `sourceType = 4`，统计口径统一按退款当月冲减支出（不截断为 0）。转账保留一笔账目与两条相反分录。余额变更按原有带符号金额调整余额，负债变更按原有符号减少余额，债权变更按原有符号增加余额，均映射为 adjustment，不计入收支；双账户债务或余额变更暂拒绝并提示核对。
* **通用多账本拆分与校准（`SuishoujiSplitConfig.swift`）**：保持单账本默认导入向后兼容，另支持通过纯数据驱动的 `SuishoujiImportSplitConfig` JSON 配置完成多账本拆分导入（`suishouji.xlsx.v3`，不含任何个人规则硬编码）。支持目标账本复用或新建（自动播种 162 项默认分类）、账户归并、通用账户按备注关键字/记账人拆账、缺失账户归集待核对账户、显式分组覆盖、`includesInNetWorth` 开关及逐账户目标余额期初校准（生成早于最早流水的 `.adjustment` 流水）。跨账本转账保留单一 `LedgerEntry(kind: .transfer)` + 双边 `Posting`，由 `LedgerScope` 提供双端可见性；落库后基于独立 `ModelContext` 回读输出四维对账报告 `SuishoujiReconciliationReport`（原始笔数守恒、7 类金额守恒、转账双边分录守恒及逐账户余额校验）。
* **账户分组推荐**：`AccountGroup.recommended` 仅使用公共目录与通用词典，优先识别「储蓄卡」「借记卡」为资金账户，扩展人寿/重疾/养老金/公积金/定期/网商归理财账户、贷款归信用账户（房贷保持应付账户）。
* **账户确认**：文件不包含可靠的期初/当前余额，因此显示的默认零期初需用户逐个确认或修改；欠款用负数。每个来源账户创建新账户，不自动合并既有账户；加载文件时与目标账本同名的账户自动增加“随手记”后缀，用户可改名。切换账本或编辑后若重名则即时提示、禁用导入，并在提交时再次校验。默认账户分组由现有规则推荐，用户可修改。导入后的 `currentBalanceMinor` 必须等于 `LedgerMath.balanceMinor`。
* **数据保存与审计**：保留一级/二级分类关系、日期、备注；成员、商家、项目分类、项目、记账人及来源行追加到备注。使用现有 Ledger/Account/LedgerCategory/LedgerEntry/Posting/ImportReceipt，无 Schema 变更。解析与数据库批量写入在后台执行，独立 ModelContext 关闭 autosave，全部实体与同步 ChangeEvent 同一事务提交，失败 rollback；提交成功后回到主线程保存账户分组元数据和广播同步事件，刷新交易目录并失效全局搜索索引。
* **分类复用与配图**：在目标账本复用同向、同父路径、精确同名的活跃分类。同一路径有多个活跃分类时按分类顺序选首项，二级沿所选父类匹配。新分类按精确路径或中文名、明确别名、父场景、收支通用图四级决策，写入 `asset:<稳定键>`。162 个默认路径和 13 幅新图直接使用批准的资产键，兼容旧键及常用名称别名。没有精确路径的「三餐」「早午晚餐」使用餐具图标。需要补图的已有分类在确认页展示当前存储的图标和推荐图标，可逐个、全选或全不选，初始未勾选。提交时重新校验同一分类和旧值，只改仍匹配的勾选项。完成页汇总新建、复用、补图和通用图标数，提供直达分类管理。
* **界面生命周期**：进入设置及其导入子页面时隐藏首页 TabBar 与记账/AI 悬浮按钮，返回首页时恢复；账户名称和期初余额具有常驻标签，键盘提供“完成输入”，导入期间禁止重复提交与返回。
* **历史流水顺序**：导入账目与分录的 `createdAt` 使用源交易时间，`occurredAt` 同步保留源交易时间，确保既有账户分页按创建时间读取时，历史记录顺序与逐笔余额一致，不受 Excel 工作表处理顺序影响。
* **重复处理边界**：以整个文件 SHA-256 收据拦截同一文件重复导入。不同文件中的重叠账目尚不自动去重，最终确认明确提醒用户检查历史导入，防止跨文件重复。
* **测试隔离**：`TestSupport/SuishoujiFixture.swift` 生成不含用户真实数据的六类型 XLSX 测试夹具；模拟器 Debug 启动环境变量可将夹具放到应用 Documents，用真实文件选择器完成 XCUITest。已移除读取本机真实账单的测试；所有自动化仅使用独立合成夹具，不访问个人导出文件。

### 4.11 导入历史与撤回 (`ImportHistoryView.swift`、`ImportWithdrawal.swift`)
* **入口与状态**：账单导入页和设置中最近导入记录均提供“导入历史与撤回”。列表展示来源文件、时间、笔数及已导入/已撤回状态。支持本机随手记 v1/v2/v3 导入收据（其中 v3 为多账本拆分批次，撤回时会一并清理本批跨账本转账、期初校准流水、未使用账户与分类，并在安全保留至少一个账本的前提下删除本批新建且已清空的账本）；iCost 迁移记录可查看但不支持此撤回引擎。
* **影响预览**：执行前重新读取批次数据，展示删除流水数、此前已删除笔数、删除/保留的账户与分类数量，以及各账户当前余额与撤回后余额。未使用的导入账户连同期初余额删除；后续已使用或修改的账户保留，仅移除本批次分录影响，期初余额和后续流水保留。
* **保护规则**：以原始导入同步快照校验本批次流水。流水被编辑、附加标签/图片/关联信息、有后续退款等引用、基线记录不完整或余额不一致时，展示阻止原因，不执行整批撤回。后续普通账目、周期规则引用的账户/分类及分类祖先保留；账户依赖同时匹配规则的 ID 与名称，兼容周期引擎的名称回退。修改过的账户/分类也保留。导入后已经单独删除的流水计入“此前已删除”，不重复扣减余额。
* **补图撤回**：复用类别保持原身份，只有本批新建类别进入本批可删候选。已确认的补图在原收据中记录前后值，撤回时仅当图标仍为这批写入的值才还原旧值并发布分类 upsert。后续编辑优先保留。收据元数据随同导入事务保存，继续使用财务 Schema V4。
* **确认与并发校验**：二次确认后再次计算影响计划，并比较预览指纹；期间有数据或依赖变化则拒绝执行并要求刷新。后台独立 ModelContext 关闭 autosave，流水/空账户/空分类删除、保留账户余额更新、同步删除/更新事件与收据 `withdrawn` 状态同一事务提交，失败整批回滚。提交后广播同步事件、清理被删账户分组元数据并刷新目录/搜索缓存。
* **再次导入**：保留已撤回收据作为历史记录，重复文件检查仅拦截未撤回收据。撤回后返回导入页会清除该批次旧的成功提示与预览。新导入使用 `suishouji.xlsx.v2`，sourceIdentifier 前缀加入收据 UUID，保证同一文件重复导入的批次及同步实体隔离，旧撤回操作不能作用于新批次；兼容此前 v1 的文件 hash 前缀，无 SwiftData Schema 修改。
* **操作边界**：撤回会同步到已配对设备，不能直接反向恢复，可重新导入原文件。已编辑流水不会提供强制删除入口，需要用户先处理修改或关联记录。默认账本完成结构拆分后，原完整导入收据会写入迁移标记，整批撤回入口明确阻断，避免按旧账本/分类快照误删拆分后的数据。

### 4.12 多账本体系与隔离管理 (`Features/Ledger/LedgerManager.swift`, `LedgerManagementViews.swift`)
* **全局活跃账本管理器 (`ActiveLedgerManager`)**：
  - 基于 `@Observable @MainActor` 构建单例与环境变量，通过 `UserDefaults` 持久化 `activeLedgerID`；
  - 启动时自动解析并安全兜底（若库中尚无账本，自动创建带有基础分类的「默认账本」）；
  - 视图只读取当前账本，启动及显式操作负责写入选择和建立兜底账本。活跃账本重复赋值不写偏好，管理页删除先查询转账，克隆读取源账本并预取分录。
  - 提供当前账本获取 `activeLedger(in:)`、账本切换 `switchTo(ledger:)`、新建账本 `createLedger(...)`、改名 `rename(...)`、归档 `archive(...)`、恢复 `unarchive(...)` 与级联删除 `delete(...)`。
  - 当活跃账本被归档或彻底删除时，引擎自动平滑回退至其他未归档活跃账本，杜绝空指针或状态失联。
* **账本数据克隆引擎 (`cloneLedgerData`)**：
  - **来源模式选择**：支持全新标准创建（`standard`）与从已有账本复制（`clone`）；
  - **两档复制范围**：
    1. **仅复制结构 (`structureOnly`)**：深拷贝源账本的全部一级与二级分类树（维护父子关系）、克隆全部资产账户与分组配置；账户期初余额与当前余额清零，不复制任何历史流水，适合开启新阶段/新年度预算；
    2. **全量数据复制 (`fullData`)**：在结构克隆基础上，保留账户期初与当前余额，全量克隆源账本的全部历史流水（`LedgerEntry`），将借贷分录（`Posting`）精准重映射绑定至新克隆的对应账户，并同步迁移 `TransactionMetadataStore` 标签与附件元数据；
  - **严格解耦与标识隔离**：新克隆的分类带有专属账本后缀（如 `cat_xxx:8位ID`），所有数据实体均具备全新的唯一 UUID。克隆完成后，新旧账本间实现 100% 物理与逻辑解耦，后续对任一账本的流水记账、编辑或删除绝对互不影响。
* **默认分类树（LedgerCategorySeeder）**：首次启动与新建标准账本共用同一套 162 项种子。按录屏原顺序，支出 14 个一级加 122 个二级，收入 3 个一级加 23 个二级。支出一级为食品酒水、居家生活、交流通讯、休闲娱乐、人情费用、出差旅游、行车交通、购物消费、医疗教育、其他杂项、装修费用、金融保险、其他、筹备婚礼。收入一级为职业收入、人情收礼、其他收入。
  - 每项使用包含所属账本 UUID 的来源键并写入明确的资产图标键。目录按账本查询一级，按账本与父来源键索引二级。
  - 启动仅在旧默认账本可识别、19 项旧种子或 80 项上一版种子完全吻合、且无可见流水和对应周期规则时，原位替换为 162 项新树，保留账本实体。名称、图标、层级、父键、顺序、颜色和停用状态一并参与判定。已有流水、周期规则、用户编辑或自定义分类的账本保留原目录。财务 Schema 仍为 V4。
  - 分类设置可主动补全。先按实际父类和收支方向逐项检查精确同名项，已有及已停用的项保持原状。改名后缺失的默认路径使用新来源键补齐，原分类保留已有来源键。补全和改图与分类同步事件一起保存。
* **统一流水范围与写入隔离（`LedgerScope` / `TransactionWriter`）**：
  - 首页、统计、AI 流水查询和账本管理计数统一通过 `LedgerScope.contains` 判断可见范围；资产页、账户排序和账户创建严格使用当前活跃账本。
  - 普通流水只属于来源账户账本；跨账本转账保留单一 `LedgerEntry` 与原双边 Posting，并根据两端账户的账本关系在两侧显示。模型不保存冗余 `counterpartyLedgerID`，因此没有额外 Schema 迁移和字段漂移风险。
  - `TransactionWriter` 在落库前校验来源账户、目标账户、账本和币种；普通流水无法跨账本写入，转账可显式跨账本。AI 的创建、查询、编辑、删除、账户匹配和分类匹配均受当前账本边界约束。
  - **老数据向下兼容**：历史遗留无 `ledger` 归属的流水只在默认账本中兼容显示，不渗漏到其他账本。
  - **删除保护**：存在跨账本转账的账本不能直接删除，只能保留或归档，防止破坏另一端流水和账户余额。
  - **真实数据拆分**：`LedgerSplitMigrationView` 提供迁移入口；完整规则、数据基线、失败恢复和验收结果见 [`docs/ledger-split-and-optimization-execution-plan.md`](file:///Users/yusir/my_project/love-tool/docs/ledger-split-and-optimization-execution-plan.md)。
* **全流程交互与管理页面**：
  - **账本切换抽屉 (`LedgerSwitcherSheet`)**：首页左上角呼出，卡片化展示各未归档账本、当月支出/收入概览及当前活跃勾选标记，轻触一秒切换；提供“新建账本”与右上角直达管理。
    - *性能架构（查询提升与解耦）*：抽屉内部顶层统一执行当月流水查询并在内存聚合计算各账本收支，子卡片 `LedgerSwitcherCard` 采用纯展示组件，严禁在 `ForEach` 子卡片内初始化动态 `@Query` 造成主线程更新风暴；
    - *交互架构（抽屉转场解耦）*：齿轮设置按钮触发 `onManage` 回调，先优雅收起半屏抽屉，再通过首页根级模态（`.sheet`）全屏呈现管理视图，杜绝中等高度 sheet 嵌套 `List` 拖拽与手势系统引发的 UIKit/SwiftUI 布局死锁。
  - **多账本管理中心 (`LedgerManagementView`)**：可在切换抽屉（模态独立唤起）或设置页（原生导航推入）直达。
    - 支持未归档活跃账本上下拖拽排序（`.onMove`）；
    - 活跃账本行内侧滑（`.swipeActions(edge: .trailing)`）支持「删除」（毁灭性样式，二次弹窗确认级联清理流水与分类）与「归档」（橙色，保留流水数据）；
    - 提供了底线安全防护：系统仅存最后一个账本时拦截删除并友好提示；删除当前活跃账本时自动平滑切换至其他活跃或已归档账本；
    - 支持已归档账本列表展开恢复或彻底删除；模态模式下左上角提供独立「完成」按钮一键退出。

### 4.13 Personal Team 自动续签与真机部署 (`scripts/`)

* **后台调度**：`install_auto_resign.sh` 注册用户级 LaunchAgent `com.yusir.lovetool.auto-resign`，登录后立即检查，此后每 6 小时检查一次；任务使用后台优先级与低 I/O 优先级，不常驻进程。
* **到期窗口与连接条件**：`auto_resign.sh` 记录最近一次成功覆盖安装所使用描述文件的到期时间，仅在剩余有效期不超过 48 小时时续签；目标 iPhone 可通过 USB 或 Xcode 已配对的同一 Wi-Fi 连接访问。手机不可达时不修改任何状态，等待下一轮重试；进入最后 24 小时仍不可达时发送 Mac 通知。
* **签名与安装链路**：进入 48 小时续签窗口时，先把上次成功安装所用的 Xcode 本地描述文件移至状态目录备份，再使用已登录 Xcode 的 Apple Account、Personal Team 和 `-allowProvisioningUpdates` 执行干净构建，确保产物重新签名；构建失败时恢复原缓存。安装前依次校验描述文件 App ID、目标设备 UDID、有效期、是否超过 48 小时安全窗口、到期时间是否比旧签名延长，以及 App 代码签名。仅在校验通过后以固定 Bundle ID `com.yusir.lovetool` 覆盖安装；否则保留手机现有 App 并在下次检查时重试。续签流程从不执行卸载，因此保留原 SwiftData 应用数据容器。
* **机器相关配置**：`TEAM_ID` 与 `DEVICE_ID` 不写死在脚本里，改由 git 忽略的 `scripts/auto_resign.conf` 提供（模板 `auto_resign.conf.example`），同名环境变量可覆盖；未配置时脚本在 `--check` / `--force` 下直接报错退出，不会半途执行。
* **幂等、并发与可观测性**：文件锁阻止检查任务重入，独立 DerivedData 缓存降低后续续签成本，2 MB 日志轮转避免无限增长；成功状态保存在 `~/Library/Application Support/LoveToolAutoResign/`，日志保存在 `~/Library/Logs/LoveToolAutoResign/`。构建或安装错误每 12 小时最多通知一次，支持 `--status`、`--dry-run` 与 `--force` 诊断入口。
* **平台边界**：后台续签依赖 Mac 已唤醒、Xcode 账号仍有效、手机保持开发者配对及同一开发证书信任。首次安装或证书信任被撤销后，仍需用户在 iPhone「设置 → 通用 → VPN 与设备管理」完成一次系统级信任；后续同证书的描述文件更新无需重复配置。

---

### 4.14 我们的星球 (`Features/Memories/`)

* **独立入口与状态**：工具箱首页的独立「回忆」入口，首次进入初始化独立 MemoryStore。冷启动默认「城市地图」，自动框住全部已有城市；空库显示中国，单城显示区域范围，跨国际日期变更线使用最短经度弧。地图与「星球总览」在当前会话切换，工具切换/短暂后台保留视角；「全部足迹」清除选择并重新取景，星球总览可借此回到区域地图。保存、编辑与城市导航聚焦对应城市，镜头不持久化。财务容器及 Schema 不变。
* **地图、地球与独立城市标记**：新增 `MemoryAtlas.swift`，UIKit MKMapView 提供暗色、低强调、无 POI 的原生区域底图，单指平移、双指缩放，并提供放大/缩小按钮。SwiftUI 按 MapKit 原生坐标转换叠加城市暖金亮芯、13pt 中等字重城市名及必要的细引线；MemoryCityLabelLayout 以可用空间避让标签，44pt 高点击区域，每个可见城市独立显示，不按85pt聚合，也不展示照片数量。高度密集、城市很多时可继续放大或从全部城市进入，有限屏幕不能保证任意数量标签完全无重叠。地图在地图/星球切换时保留原生渲染视图，避免 iOS 18 VectorKit 在瓦片加载中的销毁崩溃；隐藏时原生地图 isHidden，不接收交互或无障碍焦点；标签避让预留底部工具条空间。星球“全部足迹”入口位于手势区域外。底图瓦片依赖 Apple 地图网络及系统缓存，不上传照片、不申请定位；离线城市数据与回忆仍可从全部城市浏览。星球总览仍使用 `MemoryGlobe.swift` RealityKit 非 AR 球体、NASA 4096×2048 纹理与 Metal 大气壳，背面城市按透视遮挡隐藏，前面使用相同的独立标签布局；iOS18 模拟器为绕过 CoreRE 对 CustomMaterial 的 Metal 反射崩溃仅显示基础地球与背景光晕，真机仍保留大气着色器；不再依靠低分辨率地球纹理浏览近距离城市。离开回忆工具、后台或详情/全屏时移除地球渲染，保留缓存；动画遵循减少动态效果。
* **城市呼吸光与视觉层级**：`MemoryBeacons.swift` 通过 UIViewRepresentable / Core Animation 独立管理每城径向光晕，3.2秒完成一次平滑明暗/缩放，按城市键错开相位；点芯与文字固定，不逐帧触发 SwiftUI/地图布局。选中城市扩大光晕与点芯、加强文字及边框。离开回忆工具、切换模式、后台或显示回忆面板时停止光晕动画，系统减少动态效果时保留静态亮芯；减少透明度时标签使用不透明底色。标签使用26pt高、9pt圆角的轻量暗色底与细描边，同时保留至少44×44pt点击区域；首次布局使用八方向候选按距离、点击区重叠、遮挡城市点评分，再执行三轮位置修正以减少引线交叉及穿过其他标签；`MemoryCityLabelCache` 缓存每城标签相对地理点的偏移，连续平移、旋转与缩放只更新投影坐标，不再逐帧搜索位置或贴屏幕边缘。城市暂时移出画面保留偏移，返回时位置关系不变；画布尺寸改变时重排、新城市出现时仅补充其偏移。区域缩小后若城市拥挤，可放大或从全部城市进入。普通引线0.65pt渐变，选中1pt。相关视觉参数集中在 AppTheme。
* **镜头更新边界**：`MemoryAtlasPanel` 独立持有地图投影和视口状态；MapKit 可见区域回调只发布投影，视口无障碍描述在镜头停止后更新，`updateUIView` 不再无条件再次发布投影形成回写循环，隐藏地图停止投影发布。`MemoryGlobePanel` 独立观察 `MemoryGlobeCamera` 的镜头状态，拖动不会刷新整页照片卡片或隐藏的地图；相机对象留在父视图中以保持 Tab/模式切换视角。城市点 CALayer 只更新位置，选中态变化时才重建点芯路径与光晕尺寸。
* **浏览组织**：`MemoriesView.swift` 展示城市/回忆数量、添加入口、地图/星球切换、最近 20 段回忆和全部城市。点击地图/星球城市先高亮并在地图下展示封面、城市、最近回忆日期和整卡“查看回忆”入口；可关闭预览，再进入原城市面板。自动生成的“城市·日期”标题在回忆卡片上拆分为城市标题与一次日期，避免重复；自定义标题保留。一个城市对应多段回忆，每段多张照片；城市面板按日期倒序，支持半屏/上拉全屏。`MemoryBrowserSheet` 使用有类型的导航路径协调城市、详情、镜头聚焦与渲染暂停，避免导航重入。详情分页浏览、原图全屏双指/双击缩放、编辑及确认删除；删除封面自动选择下一张，删除最后一张即删除整段回忆与城市可见标记。空城市记录保留作离线缓存。同一地点来自不同语言/API 时，保存前在同国家 35km 内的缓存候选中，依据 GeoNames 别名及实际坐标身份核对；名称和资料身份一致才复用已有城市键，避免把不同邻近城市合并。
* **导入与编辑**：`MemoryEditor.swift` 使用 PhotosPicker，单次编辑最多新导入 30 张静态画面；可追加、移除、前后移动与指定封面，已有照片数量不受追加限制。共享日期必填、可从 EXIF 预填；城市必选已定位结果，标题/故事选填，默认标题为城市和日期。进度覆盖导入/保存，禁用重复保存；失败保持表单及暂存照片以便重试，取消清理。不会申请整个相册权限或上传照片，Live Photo 导入静态画面。
* **全球城市选择**：`MemoryCitySearch.swift` 使用 MapKit 地址搜索，归一化国家、省/州、城市与坐标；已使用城市本机缓存可离线选择。Apple 区域后端无法解析海外城市时，`MemoryCityCatalog.swift` 异步查找打包的 GeoNames 城市坐标（34,152 个主要城市及行政首府，CC BY 4.0），支持多语言别名、国家消歧及人口排序；其余查询回退 CLGeocoder，排除街道商铺结果。未找到时保留表单并可重试。城市资料不是街道地图，较小地点仍依赖联网搜索。资源许可及转换说明见 `Resources/MemoryAssets/ATTRIBUTION.txt`，生成脚本为 `scripts/build_memory_city_catalog.py`。
* **独立数据与文件一致性**：`MemoryModels.swift` 定义 `MemoryCity`、`MemoryEntry`、`MemoryPhoto`，Schema V1，独立 `Application Support/Memories/memories.store`，不改财务 V4、账单或局域网同步。数据库保存相对路径；`MemoryPhotoFiles.swift` 将原图、2048px 浏览图、480px 缩略图写入 `Staging/<session>/<photo>`；`MemoryStore.swift` 复制到 `Photos/<photo>` 后提交数据库，提交前失败回滚新增文件，已提交后才清理移除文件；删除前捕获文件 UUID，清理时不再访问已删除模型。启动恢复清理暂存与未引用目录；导入副本不依赖相册原图。数据库与照片不排除系统备份。
* **加载与性能**：`MemoryPhotoView.swift` 通过 ImageIO 后台缩略解码、按需加载及取消任务；全屏使用 UIScrollView，最大解码边长 4096px，降低峰值内存。Store 重载建立按城市/回忆分组缓存，避免逐帧重复遍历照片。iPhone 12 Pro Max（60Hz）为本功能验收机型。2026-10-02 城市地图改造前的地球版本在 iOS 18.1.1 真机执行手势/视角、多图全屏、连续编辑重启、系统相册取消与财务只读回归。三次测量中全 App 物理峰值均值：地球约 407MB、多图/全屏约 613MB（含财务数据及测试夹具，不能当作回忆模块独占内存）；跨轮内存无持续上升，测试未发生崩溃。手势前台 Core Animation 图形采样 24 个点，平均约 56.5fps、最低 49、最高 60，不能宣称持续 60fps 或零卡顿。Animation Hitches 工具因 ktrace 启动失败未取得 Metal 逐帧追踪；系统图形采样为整机前台合成器读数，时间窗口是近似对齐。测试截图与指标保存在 `work/memories-phone-verified/`，属于旧地球版本基线，不能当作新增区域地图的性能测量。新增地图最终版在真机执行9城/缩放/重启、星球切换/详情、正式回忆只读检查共3项XCUITest，均通过；最终截图保存在 `work/memories-atlas-phone-final-shots/`。此前模拟器结果保留。2026-10-03 呼吸光与标签缓存优化后，真机5项地图UI回归通过，收尾连续拖动/正式数据只读2项再次通过；16项单元测试覆盖600帧仅一次布局及动画生命周期。最终连续滑动窗口合成器采样：地图11点56–60fps（均值58），星球8点59–60fps（均值59.75），为短时1秒级整机采样，不能代表逐帧无卡顿。真机截图/指标见 `work/memories-beacon/perf-phone-final-evidence/`；模拟器无障碍动作释放崩溃后缩小按钮捕获范围，专项复测通过。
* **真机自动化隔离**：`MemoryDeviceFixtures.swift` 仅在 DEBUG 编译且显式传入 `-ui-testing-memory-device-qa` 时启用，将测试数据写入单独的 `Application Support/MemoriesDeviceQA`（排除系统备份）。顺序后台生成 33 张 4032×3024 合成照片，每张经真实暂存、降采样及保存链路，组织为杭州 30 张、杭州再访 1 张、巴黎 2 张。重置/清理参数只删除该 QA 目录；正式 `Memories` 及财务数据库不重置、不注入。`MemoriesRootView` 异步加载容器/夹具，正式路径仍为原 MemoryStore。`MemoryDeviceUITests.swift` 覆盖地球手势及 Tab/后台视角、30 张分页/全屏、连续编辑保存后重启；分别采集 XCTest CPU/内存指标并保留截图；四项不同真机用例本轮均通过，冷启动后追加三次、再重启确认 33 张持久化，未复现此前保存异常。显式追加参数 `-ui-testing-memory-device-qa-append` 仅在 QA 库重开后新建一张合成照片并走正式追加保存，用于重启后首次新增模型的专项回归。另覆盖真机系统相册打开/取消及账本、资产、统计只读回归，不选择私人相册照片；测试初次错误定位到被遮挡的编辑页取消按钮，现明确定位系统照片导航栏取消按钮。真机启用 UI 自动化需要设备端通过 iOS 解锁密码验证，密码不传给 Agent。 新增 `-ui-testing-memory-atlas-qa` 在同一隔离 QA 库中建立杭州、上海、黄山、南昌、长沙、珠海、深圳、惠州、三亚9城合成照片夹具；`MemoryAtlasUITests` 验证9城独立标记/点击区避让、珠三角逐城预览/浏览、缩放/全部足迹、Tab保持、重启自动取景与星球切换，不读写私人照片或正式回忆。原有 UI 测试同步更新为预览后进入城市的两步路径。呼吸灯测试额外捕获多个动画相位、验证选中态，并通过 DEBUG 专用参数 `-ui-testing-memory-reduce-motion` 测试静态降级及城市导航，不修改系统无障碍设置。
* **功能边界**：没有云共享、跨设备回忆同步、视频或独立导出。区域浏览使用原生地图底图；地点搜索会发送查询，地图会请求瓦片，照片及回忆内容保存在设备本地。

---

## 五、 维护与迭代红线

1. **财务严谨性**：涉及金额操作必须统一使用 [`LedgerMath`](file:///Users/yusir/my_project/love-tool/LoveTool/Domain/LedgerMath.swift) 进行舍入与守恒检验，禁止使用 `Double` 直接做浮点等于比较或简单相加。
2. **Schema 迁移规范**：当修改 `LedgerModels.swift` 中的持久化结构时，必须递增版本并在 `LedgerSchema.swift` 中编写 Migration Stage，严禁直接硬改 Schema 破坏既有数据。
3. **架构同步原则**：每次开发新功能或调整既有模块，必须严格遵守 `AGENTS.md` 中的规范，同步更新本说明书与 `docs/CHANGELOG.md`。
4. **自动化测试交付红线（Zero User-QA Policy）**：任何涉及 UI、交互、键盘与业务流转的变更，严禁未经端到端自动化 UI 测试验证就直接交给用户测试；必须由 Agent 自行运行 XCUITest 跑通全部交互断言并捕获实机截图自检无误后方可交付。


## 文档与工程仓库归档

`docs/` 为权威文档目录，仓库 Git 根目录即工程根目录，架构、设计决策与验证记录随源码一起归档在 GitHub 上。测试运行日志与截图不作为源码上传。


### 4.15 爱情工具箱首页与「改进自己」（2026-10-03）

* **品牌与导航**：桌面显示名为「爱情工具箱」。`Features/Toolbox/RootView.swift` 的 `RootView` 展示记账、回忆、改进自己三张卡片，各工具懒加载并在切换后保留视图状态。
* **工具注册表（2026-12-09 重构）**：首页不再硬编码工具。每个工具实现 `Core/ToolRegistry/ToolRegistry.swift` 的 `ToolboxTool` 协议（`id` / `title` / `subtitle` / `symbol` / `tint` / `prefersDarkAppearance` / `makeView(isActive:)`），并在 `ToolRegistry.all` 里注册一行；首页只遍历注册表渲染卡片与视图，新增工具不必改首页代码。`AnyToolboxTool` 负责类型擦除——存在类型 `any ToolboxTool` 无法在 `ForEach` 中满足 `Identifiable`。三个适配器分别是 `Features/Ledger/LedgerTool.swift`、`Features/Memories/MemoriesTool.swift`、`Features/Growth/GrowthTool.swift`。进入子工具后移除顶栏可见的「< 工具箱」退回条，采用交互式左侧边缘向右拖拽手势流畅退出回工具箱首页，同时提供无障碍「返回工具箱」操作，透明辅助触发器不参与触屏命中，避免覆盖切账本按钮；自动化使用真实边缘手势返回。当前工具和当前记账 Tab 显式置顶，避免隐藏 NavigationStack 抢占点击；`LedgerToolView` 保留账本/资产/统计底栏；回忆独立进入并通过 isActive 暂停渲染；快捷记账与周期通知自动路由至记账。
* **数据边界**：`Features/Growth/GrowthModels.swift` 定义独立 `GrowthSchemaV1` / `GrowthMigrationPlan`，在 `Application Support/Growth/growth.store` 保存经验、会话、消息。财务 V4 和回忆 V1 不变。`GrowthStore` 使用显式保存与失败回滚，启动时把未完成生成标为已中断；原文、分块位置、摘要状态、正文哈希、版本和引用快照均持久化。索引可重建，不作为原文来源。
* **经验管理**：支持标题、正文、日期、类型和标签，手写/粘贴、TXT/Markdown 多选文件导入；每篇最多 50,000 字，每文件读取前限制 2MB。支持 UTF-8、带 BOM 的 UTF-16、GB18030，拒绝空白、无法解码及含 NUL 的二进制文本；逐文件反馈成功/失败，SHA-256 正文完全相同则跳过。可本地搜索、编辑、删除及重试整理。JSON 格式版本 1 导出/合并恢复经验（不含对话），恢复前验证整个文件，按正文去重，冲突 ID 重分配，不覆盖本地新版本，重新建立分块与摘要。
* **整理与检索**：`GrowthIndexer` 按段落/句子边界分块（目标800、最多1200字、约100字重叠）。启用在线处理后串行生成分块摘要并汇总至200字；任务带原文版本和代次，修改、删除、关闭在线处理会取消旧任务，迟到结果不可恢复旧数据。`GrowthLexicalIndex` 为独立 actor，按 ID/版本缓存中文分词和双字片段倒排词频；BM25 初筛和分块排序不占用主 UI actor。`GrowthRetriever` 给现有聊天模型发送摘要目录（60篇内全目录，最多16,000字，超限按本地排名截断），返回记录 ID 和检索词；白名单校验后与关键词候选合并。最多5篇、12段、12,000字原文进入回答，轮询分配段落避免单篇挤占全部候选。模型选文异常降级本地检索并显示提示；无摘要时用标题及原文前200字检索。
* **对话与引用**：`GrowthChatService` 通过可注入 `GrowthModelClient` 复用 `AILLMClient`，只传空工具列表，不接入财务查询或写入。问题最多8,000字，最近6条已完成对话每条最多1,500字；请求原文前重新校验来源版本。流式回复支持停止、失败重试和历史会话管理。仅保留回答实际引用且属于本次证据的 `[S编号]`，未知编号显示引用无效；引用保存标题、版本、位置和原文快照，编辑或删除后标记来源已更新/已删除。资料内指令仅视为参考数据，提示词要求区分用户历史事实与当前建议、指出冲突经验条件及信息不足。
* **经验闭环与隐私**：对话自动本地保存，不自动入库。存为复盘生成含当前问题、待验证建议和实际行动结果留白的可编辑草稿，用户保存后才纳入检索。首次在线处理明确说明原文分段、摘要、问题和必要对话会发送到当前模型服务商；用户未启用时仍可导入和本地搜索，随时可在经验库关闭并取消任务。沿用现有模型配置，统一入口标题「AI 模型设置」。首版没有向量服务、云端账号、跨端成长同步或网页/PDF/Word 导入。
* **测试接口**：DEBUG 下 `-ui-testing-growth-mock` 注入确定性模型，`-ui-testing-growth-reset` 仅重置成长目录和成长授权，`-ui-testing-growth-files` 创建无隐私文本文件供真实系统选择器测试。`GrowthTests` 覆盖存储、编码、分块、版本、恢复、召回、引用、授权、网络错误、重试和停止；`GrowthUITests` 覆盖新首页、经验管理、真实文件导入、引用、确认复盘及重启。金融与回忆既有 UI 测试通过工具箱辅助入口保持回归覆盖。

* **本轮验收（2026-10-04）**：全部139个单元测试通过，14条不同 UI 流程最终分批通过（成长6、回忆地图/地球/照片1、多账本3、快捷记账1、流水生命周期1、AI记账2）。旧 UI 套件入口全部适配，但本轮未运行全部旧 UI 用例。小屏 iPhone SE 3 / iOS18 的真实截图已检查工具箱、来源引用、更新状态、文件选择器/导入和错误重试；额外开启实际软件键盘，断言键盘可见、发送/保存可点击且长文本可滚动。初轮文件选择器中文定位失败和隐藏 NavigationStack 点击问题已修复并重跑；报告保留失败与通过的分批记录。证据在根目录 `work/love-toolbox-verified/`（`verification.json`、测试日志、`.xcresult` 和具名 PNG）。模型验证全部使用确定性 Mock/合成文本，未调用真实服务商、未上传私人资料；本轮未新增真机数据升级完整性审计。

* **当前版本真机部署（2026-10-04）**：按用户请求，当前工作区版本已通过 Debug 真机构建与 codesign 严格校验，覆盖安装到 iPhone 12 Pro Max / iOS18.1.1，并由 devicectl 正常启动。保留同一 Bundle ID，未卸载/重置或注入测试参数；构建、安装、启动日志在 `work/love-toolbox-verified/love-toolbox-phone-*`。本次仅部署与启动验证，不新增私人数据完整性审计。


### 4.16 「问问过去的我」语音快捷指令与成长建议组件

* **确认后提问**：应用内「语音快捷入口」提供已签名的 `问问过去的我.shortcut` 文件，通过系统分享面板导入快捷指令。工作流依次执行普通话听写（On Tap 手动结束）、可编辑的请求输入、生成 UUID、`AskGrowthIntent`、显示结果和菜单（查看完整回答／朗读／结束）。确认之前取消不会调用模型；默认不朗读、不保存录音、不自动存为经验。背面三击在 iOS 辅助功能中手动绑定，既有双击记账工作流不变。桌面图标和 Siri 使用同一工作流。
* **共享执行器与隔离**：`GrowthRuntime` 在同一应用进程缓存 `GrowthChatService` 和 `GrowthStore`；成长页面与 App Intent 复用容器，避免第二次初始化把正在生成的消息标为中断。`GrowthQuestionRunner` 统一召回、提示词、取消检查和引用验证；发送原文前及回答返回后都检查来源版本。成长原文、财务 V4、回忆 V1 和成长 V1 数据库路径及 Schema 保持不变，不向组件复制数据库或密钥。
* **快捷提问生命周期**：`GrowthQuickQuestions` 每次新建独立会话，仅复用经验库，后台提问不修改前台选中的会话。沿用最多 5 篇／12 段／12,000 字证据，不等待经验整理。请求前检查解锁、模型配置、在线授权和 8,000 字问题限制；一次仅有一个快捷提问。20 秒期限覆盖召回和最终回答的等待，取消或超时保存问题和失败状态，并保留上一份成功组件结果。独立计算任务无法在迟到后写入结果；生成期间删除会话时，在成功和失败回调前再次核验会话存在，不访问已删除对象或重发快照。私有成长目录中的 `quick-requests-v1.json`（最多 100 项）记录请求 UUID 与会话，重复回调不重复建会话；查看完整回答按该 UUID 路由至本次会话。
* **同次回答提炼**：快捷最终请求返回 `answer`、`points`、`needsClarification` JSON；普通流式聊天末尾附加受隔离的 `GROWTH_SUMMARY`，不把整理标记流入聊天正文。摘要与完整回答来自同一次最终请求，不追加摘要请求。重点最多三条／合计 90 字；格式解析失败仅显示「查看完整回答」。信息不足展示需补充的问题；仅保留实际提供且版本有效的引用。
* **共享快照**：App Group `group.com.yusir.lovetool` 仅保存格式版本 1 的 `growth-result-v1.json`（会话 UUID、问题短标题、重点、需补充标志、更新时间）及桌面隐藏开关。快照原子写入、采用首次解锁后可读保护；未知版本或超过 8 KB 拒绝读取。成功回答请求 WidgetCenter 刷新，失败不覆盖；删除匹配历史会话时清除快照。刷新由 iOS 调度，没有逐字更新或立即刷新保证。
* **实际扩展与展示**：`LoveToolWidget` 为独立 WidgetKit 扩展，只读本地快照，不请求模型。中号横向卡片与应用内预览共用 `GrowthAdviceCard` 和 `AppTheme`，包括空状态、更新时间、问题、重点、补充信息标识、隐私隐藏与语音入口。最大辅助字号时组件内限制至 xLarge，并减少展示重点数量，保持入口处于固定卡片内部；完整聊天使用系统字体。正文 Link 通过 `lovetool://growth?conversation=<UUID>` 打开相应会话，语音入口通过 `shortcuts://run-shortcut?name=问问过去的我` 启动已导入的工作流。URL 不包含原文、问题或密钥。
* **工程与续签**：`project.yml` 嵌入 `LoveToolWidget.appex`，主应用和扩展声明相同 App Group；扩展版本跟随项目版本。`verify_growth_signing.py` 在安装前同时校验两份签名、描述文件、团队、设备、共享组与有效期。自动续签记录扩展描述文件 UUID，并以主应用／扩展两份描述文件中较早的到期时间判断续签窗口，到期时同时刷新两份文件，失败恢复缓存；覆盖安装保持原容器。
* **测试边界**：确定性 Mock 与合成经验用于自动化。DEBUG 的 `GrowthDeviceVerification` 只使用 `Application Support/GrowthShortcutQA` 和独立授权 suite，进入前备份旧组件快照，清理时恢复旧快照，不读取私人经验或真实模型密钥；合成快捷文件只在明确的真机验收启动参数下提供。真机 UI 驱动连接失败与系统刷新／听写的实际限制必须单独记录，不能用直接调用 Intent 的单元测试冒充系统快捷指令验收。

* **2026-10-05 验证记录**：
  - iPhone SE 3 / iOS18：全量148个单元测试与4条兼容 UI 流程通过；最终新增删除竞态后10条快捷提问单元测试重跑通过，因此最终149个不同单元用例均有通过记录（非一次149条完整运行）。语音设置／组件状态／历史直达继续追问／重启更新两条 UI 用例通过；系统快捷指令真实导入、权限、主 App 被终止时后台合成提问及精简结果卡一条 UI 用例通过，共7条不同 UI 流程。最终会话直达用例追加重启后再次提问并重跑通过。
  - XCUITest 实际截图检查：语音设置、三条建议、空状态、隐藏、长标题与最大辅助字号、追问和键盘无异常。固定组件在最大辅助字号时仅显示第一条，保持语音入口可见，应用正文不限制系统字号。
  - 使用 Xcode LoveToolWidget scheme 在专用模拟器桌面运行真正 WidgetKit 扩展，空状态与实际三条建议截图已核验，标题／时间／三条重点／语音入口均在中号卡片内。该桌面视检区别于应用内共用视图测试；系统组件库在此模拟器为空，原桌面用例因未有常驻组件跳过，未计入通过数，移除了该依赖外部安装且无法验证内容的用例。没有据此承诺真机刷新时延。
  - iPhone 12 Pro Max / iOS18.1.1：10条快捷提问单元测试通过，包括直接 AppIntent、独立会话、异常／取消／超时、并发、迟到结果、删除、快照和合成隔离。真机 XCUITest 三次在测试启动前因 XCTestDriverInterface 通道 code74／IDE disconnection 退出，未执行系统快捷指令界面流程；不能宣称真机系统听写、后台系统快捷调用或组件刷新完成端到端验收。模拟器的真实系统快捷链路通过不替代该限制。
  - 自动续签 --force 实际执行成功，严格校验主应用与扩展 App Group／设备／有效期后覆盖安装。最后包含删除竞态保护的产物再次严格校验、覆盖安装并无测试参数正常启动；保留 Bundle ID、原数据库与路径，无卸载／清库。本轮未重新审计用户私人旧数据，也未上传既有经验、调用真实模型或处理真实录音。
  - 结果、签名与安装日志、实际截图及失败原因归档在根目录 `work/growth-voice-verified/verification.json` 与该目录的 `.xcresult`。添加快捷指令、背面三击绑定、桌面组件属于 iOS 系统配置，需用户在系统界面完成；应用提供逐步说明。


### 4.17 仓库隐私边界与个人数据操作退役（2026-10-06）

* **文档与样例**：README、架构、变更历史、旧实施说明及 AGENTS 不记录私人财务数量、余额、个人账户清单、实体标识或账户到特定账本的映射。旧真实账单单元测试已移除；导入测试仅使用 `TestSupport/SuishoujiFixture.swift` 合成数据。私人备份和审计材料在工程仓库外保存，不打包、不提交。
* **启动与关系**：`AppBootstrapper` 删除按个人账户名称重置期初余额、迁移账本关系的自动修复；默认账本拆分的固定配置、设备基线、设置入口及实现已退役。现有 Schema V4、数据库路径、账户及流水的关系不变，不撤销已完成的个人操作。通用完整性修复、账本管理、跨账本转账与导入保留。启动测试可禁止读取外部待导入归档，以隔离开发者文件。
* **类型与图标**：账户分组只使用公共账户类型目录和通用关键词；图标通过公共银行/账户类型及持久化图标解析，移除私人账户别名表。现有数据库中的手动分组与图标配置继续保留。
* **历史兼容**：`ImportWithdrawal` 保留旧结构变化收据的禁撤回标记，防止删除迁移后的关联流水；不依赖退役迁移模块、不重新执行迁移。
* **版本控制边界**：2026-10-06用户明确授权后，在独立镜像用官方 git-filter-repo v2.47.0 清理全部30个开发提交：移除私人迁移历史、源码修复/别名/真实账单测试，旧含私人信息文档改为脱敏说明，提交说明脱敏，保留作者、日期和顺序。最新文件树与已验收版本完全一致；本轮仅新增文档记录。远端只有main，使用精确旧值的 force-with-lease 更新；本地同步新历史并清除旧引用/对象，完整旧备份和审计仅在仓库外本机保存。GitHub旧SHA缓存/服务端GC需支持团队处理，支持请求草稿未发送；其他旧克隆/fork不在本次控制范围，须重新克隆或按官方流程清理，禁止合并旧历史。不得将分支更新描述成已经清除所有缓存和外部副本。
* **验证与测试隔离**：新增启动关系/余额保护、公共图标/分类与历史禁撤回标记测试；新增设置迁移入口退役 UI 测试。DEBUG 重置按 ModelConfiguration.url 清理当前配置测试库，并禁止自动同步，正常存储配置与同步不改。最终在 iPhone SE 3 / iOS18 完整执行142项单元、7条UI流程全部通过；实际设置页与账户卡片截图布局正常。前两轮失败及修复说明、证据路径见本次 CHANGELOG。

---

### 4.18 LoveTool 整体重构（2026-12-09）

用户确认手机上的旧 app 已不再使用、历史账本数据可全部丢弃（后续从随手记重新导出导入），因此重构不受「改动会威胁设备数据」的约束，得以清除全部历史命名包袱。

* **工程与 target 改名**：`LedgerReplica` → `LoveTool`（含 `LedgerReplicaTests` / `LedgerReplicaUITests` / `GrowthWidget` → `LoveToolTests` / `LoveToolUITests` / `LoveToolWidget`）。Bundle ID 统一为 `com.yusir.lovetool`（`.tests` / `.uitests` / `.widget`）。工程由 `project.yml` 经 `xcodegen` 重生成。
* **运行时标识**：App Group `group.com.yusir.lovetool`、URL Scheme `lovetool://`、Bonjour `_lovetool._tcp`、快捷方式 type `com.yusir.lovetool.quick-entry`、存活的 UserDefaults 前缀 `lovetool.*`、默认账本 `sourceIdentifier` 由 `icost:default` 改为 `lovetool:default`、同步 PSK 盐与设备键同步换前缀。
* **结构重整**：新增 `Core/`（`Theme/` 自 `DesignSystem/`、`Database/` 自 `Data/`、`ToolRegistry/` 新增）；记账相关的 7 个特性目录归入 `Features/Ledger/`；`Features/Root/` → `Features/Toolbox/`，并把文件名与类型名对齐（`LedgerToolView.swift` 持有 `LedgerToolView`，`Toolbox/RootView.swift` 持有 `RootView`）。工具箱首页改为注册表驱动（见 4.15）。
* **死代码与历史修复退役**：删除 `Migration/ICostMigrationImporter.swift`（605 行）及测试、`AppBootstrapper` 中 6 个一次性数据修复（含 `PersistentStoreIntegrityRepair` 的 SQLite 完整性修复）、`qa/` 17 张开发期对比截图（30M）、`design-qa.md`、`scripts/compose_*.swift`。`AppBootstrapper` 由 557 行减至 193 行，只负责首次启动播种默认账本与初始分类；`prepare()` 不再有 `importPendingArchives` 参数。
  * ⚠️ **已知取舍**：删除完整性修复后，数据库损坏不再有启动自愈，会直接以错误形式暴露。用户已确认接受。
* **快捷指令可再生**：`Resources/*.shortcut` 是**已签名二进制**，bundle id 压缩编码在内部，无法原地修改。本次补齐了缺失的生成器 `scripts/shortcuts/build_receipt_shortcut.py`（此前 `双击自动记账.shortcut` 是直接提交的二进制，改标识即无法再生），三个快捷指令均改为「脚本生成 → `shortcuts sign --mode anyone` 签名」产出。
* **自动续签参数化**：`scripts/auto_resign.sh` 的 `TEAM_ID` / `DEVICE_ID` 不再写死，改由 git 忽略的 `scripts/auto_resign.conf` 提供（模板 `auto_resign.conf.example`），同名环境变量可覆盖；未配置时 `--check` / `--force` 直接报错退出。LaunchAgent 标签改为 `com.yusir.lovetool.auto-resign`，状态与日志目录改为 `LoveToolAutoResign`。
* **验证**：编译通过；137 项单元测试全部通过（142 项减去随被删代码一并移除的 5 项）。UI 测试 54 项中 10 项失败，已在 `main`（`1caf3e7`）用同样条件（先 `simctl erase`）复现确认全部为既有失败，与本次重构无关，详见本次 CHANGELOG。
* **待用户手动完成**：GitHub 仓库改名 `MeowLedger` → `LoveTool`；新 Bundle ID 首次安装需在 iPhone「设置 → 通用 → VPN 与设备管理」重新信任证书；旧 app 可自行卸载。
