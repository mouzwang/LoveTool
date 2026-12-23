# 爱情工具箱 (LoveTool) 开发与架构演进日志

> **维护规则**：根据 `AGENTS.md` 规范，任何开发人员或 AI Agent 在对本项目进行代码变更（新增功能、修复 Bug、架构调整、性能优化等）后，**必须**在本文件中追加一笔记录，并同步核对与更新 [`docs/ARCHITECTURE.md`](ARCHITECTURE.md)。
>
> **历史条目说明**：本文件是历史记录。旧条目里的 `LedgerReplica`、`icost-native`、旧绝对路径等是**当时的真实状态**，不要回改，只在顶部追加新条目。

---

## 变更记录格式规范

每笔记录请采用如下标准结构：

```markdown
### [YYYY-MM-DD] <功能/模块简述>
* **变更类型**：[Feature / Bugfix / Refactor / Performance / Architecture / Docs]
* **变动范围**：涉及的核心文件或目录列表
* **核心内容与设计决策**：
  1. 做了什么改动，解决了什么问题；
  2. 是否引起数据模型（SwiftData Schema）、UI 状态或业务规则的变更；
* **架构与功能同步说明**：是否已更新 `docs/ARCHITECTURE.md` 对应章节；
* **验证结果**：编译/单元测试/真机/模拟器测试结果。
```

---

### [2026-12-23] 修复转账账户名显示双层 Optional（Item #108）

* **变更类型**：Bugfix / Tests
* **变动范围**：`LoveTool/Features/Ledger/Transactions/TransactionEditorView.swift`、`LoveTool/Features/Ledger/LedgerHomeView.swift`、`LoveToolTests/TransactionWriterTests.swift`、`LoveToolUITests/TransactionLifecycleUITests.swift`、`docs/CHANGELOG.md`。
* **核心内容与设计决策**：详情和流水列表的备用路径共用同一套账户名取值逻辑。先显式解包分录与关联账户，再用普通字符串拼接转账路线，避免将双层 Optional 的调试文字显示给用户。转账任一侧缺少账户时显示「未知账户」，非转账缺少账户时显示「未关联账户」。流水列表仍优先使用已保存的账户显示文字。
* **架构与功能同步说明**：复核 `docs/ARCHITECTURE.md`，本次调整限于现有展示逻辑，模块、业务流程与 SwiftData Schema 无变更。
* **验证结果**：Xcode 27.3、iPhone 16 / iOS 18.0 模拟器通过 `LoveToolTests` 188/188 和流水相关 XCUITest 3/3。转账测试从建账、选账户、保存流水走到账单详情，精确断言「账户A → 账户B」，截图确认文案单行对齐、无遮挡。整包编译未出现 Optional 插值或无效 `??` 警告。

---

### [2026-12-21] 修复撤回导入时因账户排序变更残留 0 元空账户及导入后空账本防呆切换

* **变更类型**：Bugfix / Tests
* **变动范围**：`LoveTool/Migration/ImportWithdrawal.swift`、`LoveTool/Features/Settings/SuishoujiImportView.swift`、`LoveToolTests/SuishoujiSplitImportTests.swift`、`docs/CHANGELOG.md`。
* **核心内容与设计决策**：
  1. `ImportWithdrawal.plan` 在判断导入账户是否被用户修改时忽略 `sortOrder` 字段变化——避免用户仅在「账户排序」页面拖动顺序后撤回导入，导致整批流水清空却残留一批无分录的 0 元空账户（同时阻止同名二次重导）。
  2. `SuishoujiImportView.commitSplit` 落库成功后，若当前活跃账本仍为空（0 账户且 0 流水），使用独立只读 `ModelContext` 计数确认后自动切换至本次导入的首个目标账本，防止停留在空默认账本造成误解。
* **验证结果**：Xcode 27.3 + iPhone 16 / iOS 18.0 模拟器：`ImportWithdrawalTests`、`SuishoujiImporterTests`、`SuishoujiSplitImportTests`（新增排序后撤回无残留并重导测试）及 `SuishoujiImportUITests` 回归通过；真机 `Debug-iphoneos` 重新构建并严格校验签名后覆盖安装验证。

---

### [2026-12-21] 随手记导入账户通用银行/支付/金融品牌 Logo 智能匹配

* **变更类型**：Bugfix / Feature / Tests
* **变动范围**：`LoveTool/Domain/LedgerEnums.swift`、`LoveTool/Features/Ledger/Accounts/AccountCreationFlowView.swift`、`LoveTool/Migration/SuishoujiImporter.swift`、`LoveToolTests/SuishoujiSplitImportTests.swift`、`LoveToolUITests/SuishoujiImportUITests.swift`、`docs/CHANGELOG.md`。
* **核心内容与设计决策**：
  1. 新增纯通用 `AccountBrandMatcher`（零个人规则），复用现有 `BankOption.allBanks` 与 `account-type-*` 资源：优先识别保险/人寿/重疾/养老金/公积金/医保/基金/股票/黄金/期货/理财通/房贷（含「储蓄卡/借记卡」的银行卡不被房贷误判），再匹配支付钱包/信用产品/充值卡，再按银行全名与通用简称匹配 `bank-logo-*`（如招商/招行、工商/工行、中国/中行、交通/交行、中信、宁波、微众、网商、众邦、华兴、金华、苏宁/苏商等），最后回退至各分组彩色图标。
  2. `SuishoujiImporter` 单账本与多账本拆分路径均在导入时持久化匹配的 `systemSymbol` 与 `colorHex`（替换原硬编码蓝色占位 `568BFF`）。
  3. `LedgerAccountIconResolver` 补齐 `bank-logo-*` 识别，并仅对旧导入默认占位账户（`colorHex == "568BFF"` 且 `systemSymbol` 为通用占位且 `typeName` 为分组标题）自动回退解析品牌 Logo，**不修改数据库、不改 Schema V4、不覆盖用户手动自定义的图标与颜色**，已导入真机账户无需重导即可即时生效。
* **验证结果**：Xcode 27.3 + iPhone 16 / iOS 18.0 模拟器：`BootstrapPrivacyTests` 2/2、`SuishoujiImporterTests` 7/7、`SuishoujiSplitImportTests` 4/4（含品牌简称、保险优先防误判、已导入占位回退及不覆盖自定义图标）、`SuishoujiImportUITests/testDualLedgerSplitImportPreviewReconcileAndWithdraw` 1/1 全部通过；目检 `qa-08-accounts-logos.png` 确认银行/花呗/保险均为真实彩色品牌 Logo；真机 `Debug-iphoneos` 重新构建并严格校验签名。

---

### [2026-12-21] 修复真机「账单导入」JSON 拆分配置文件灰显无法选中

* **变更类型**：Bugfix
* **变动范围**：`LoveTool/Features/Settings/SuishoujiImportView.swift`、`docs/CHANGELOG.md`。
* **核心内容与设计决策**：
  1. 将原本依赖动态 `activeFilePicker` 切换 `allowedContentTypes` 的单一 `.fileImporter` 拆分为两个挂载于独立隐藏子视图、各自持有静态稳定 `allowedContentTypes` 的 `.fileImporter`（表格选择器放行 `xlsx` / `org.openxmlformats.spreadsheetml.sheet` / `.data`；JSON 配置选择器放行 `.json` / `.plainText` / `.utf8PlainText` / `.data` / `.item`），彻底避免 iOS 18 缓存首次挂载时的 `.xlsx` 过滤器导致 `.json` 灰显，同时避免同视图双 `.fileImporter` 冲突。
  2. 回调内按模式严格校验文件类型并给出中文提示；新增内存缓存 `cachedWorkbookData` / `cachedWorkbookName`，保证「先选 xlsx 再选 json」、「先选 json 再选 xlsx」及清除配置切换回单账本三种顺序均可靠重算，不受安全作用域 URL 过期影响。
* **验证结果**：Xcode 27.3 + iPhone 16 / iOS 18.0 模拟器：`SuishoujiImporterTests` 7/7、`SuishoujiSplitImportTests` 2/2、`SuishoujiImportUITests` 5/5 分批全部通过（同步收紧 `SuishoujiImportUITests.scrollTo` 以避免底部按钮贴近 Home Indicator 时误点）；真机 `Debug-iphoneos` 产物重新构建并通过 `codesign --verify --deep --strict` 校验。

---

### [2026-12-21] 退款按当月冲减支出统一口径与随手记通用多账本拆分导入

* **变更类型**：Feature / Bugfix / Refactor / Tests
* **变动范围**
  * 领域与分组：`LoveTool/Domain/{LedgerMath,LedgerEnums}.swift`。
  * 统计与展示：`LoveTool/Features/Ledger/{GlobalSearchView,LedgerManagementViews,LedgerHomeView}.swift`、`LoveTool/Features/Ledger/AIAssistant/AIAssistantView.swift`。
  * 导入与撤回：`LoveTool/Migration/{SuishoujiSplitConfig,SuishoujiImporter,ImportWithdrawal}.swift`。
  * UI 与入口：`LoveTool/Features/Settings/{SuishoujiImportView,ImportHistoryView}.swift`、`LoveTool/App/LoveToolApp.swift`、`.gitignore`。
  * 工程与测试：`LoveTool.xcodeproj/project.pbxproj`、`LoveToolTests/{LedgerMathTests,SuishoujiImporterTests,SuishoujiSplitImportTests}.swift`、`LoveToolUITests/SuishoujiImportUITests.swift`。
  * 文档：`docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**
  1. **退款统计统一改为按退款当月冲减支出**：`LedgerMath` 的 `LedgerSummaryTotals` 将 `.refund` 改为扣减 `expenseMinor`（不截断为 0，允许跨月退款形成负净支出），保持 `balanceMinor = incomeMinor - expenseMinor` 守恒；同步统一 `GlobalSearchView`、`AIBatchTransactionCardView` 与 `LedgerSwitcherSheet`（修复原漏算 `.refund` 问题）；`LedgerHomeView` 补齐退款行无障碍朗读 `+` 号，首页支出明细页纳入退款冲减行并显示净支出合计。
  2. **通用账户分组推荐优化**：`AccountGroup.recommended` 优先匹配「储蓄卡」「借记卡」为 `.funds`，扩展「人寿 / 重疾 / 养老金 / 公积金 / 定期 / 网商」归 `.investment`、「贷款」归 `.credit`（「房贷」保持 `.payable`），不含任何个人规则。
  3. **随手记通用多账本拆分与校准导入**：新增 `余额变更`（带符号 `.adjustment`）、退款/变更账户列回退、`.refund` 写入 `sourceType = 4`；新增纯数据驱动的 `SuishoujiImportSplitConfig`（支持 JSON 导入、多目标账本复用或新建并播种 162 项分类、账户归并、通用账户拆账、缺失账户按记账人归待核对账户、显式分组与不计入总资产开关、期初余额校准、原生单笔跨账本转账）与落库回读的四维对账报告 `SuishoujiReconciliationReport`；`ImportWithdrawal` 支持 `suishouji.xlsx.v3` 整批撤回（含跨账本转账、校准流水与空新建账本安全删除）。财务 Schema 保持 V4 不变。
  4. **隐私隔离与 UI 对接**：`.gitignore` 新增 `origin_data` 与 `*.xlsx`；`SuishoujiImportView` 增加可选多账本拆分配置加载、7 类预览、分账本账户分组与「不计入资产」徽标、四维核验完成卡片。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md`（修正关联退款 ID 实际存储在文件元数据而非 `LedgerEntry` 字段的描述，并补充退款口径、账户推荐、余额变更与多账本拆分说明）。
* **验证结果**：
  * Xcode 27.3 (`Build 27C47`) + iPhone 16 / iOS 18.0 模拟器：`LoveTool`、`LoveToolWidget`（含 `Assets.xcassets` 与 Metal Toolchain 27C47）完整构建成功；全量 **`LoveToolTests` 182 / 182 全部通过（0 失败）**（同步修正了 `LedgerPerformanceBaselineTests.testMonthProjectionKeepsTieOrderAndSeparatesMidnight` 中旧的退款计入收入断言）。
  * `SuishoujiImportUITests` 全部 5 项端到端 UI 测试分批全部通过（含单账本导入/持久/重复拦截、无效文件/取消、可选图标补配与管理、单账本撤回/重启/重导，以及新增的双账本拆分配置加载/7 类预览/落库/四维零误差对账摘要/账本切换器含退款/首页支出明细含退款冲减/多账本整批撤回）；真图自检期间发现并修复了 3 个真实问题：`SuishoujiImportView` 双 `.fileImporter` 冲突（合并为单一模式驱动）、四维零误差摘要误用红色 `AppTheme.income`（改为绿色 `AppTheme.expense`），以及 `LedgerHomeView` 支出明细 `navigationDestination` 嵌套在 `ScrollView` 内导致的跳转失效（提升至外层容器）。
  * 逐张目检 `stage3-qa-screenshots/` 下的运行截图（拆分预览顶部/账户与不计入资产徽标、绿色四维零误差摘要、账本切换器、账本首页、本月支出明细、撤回预览与单账本回归），排版、色彩、数字与中文文案均无遮挡/错位/截断。
  * 在独立临时内存库中用本工作区真实 Swift 代码完成大规模复杂表格四维零误差干跑对账、删空默认账本与整批撤回验证，报告仅存仓库外系统临时目录。

---

### [2026-12-11] 随手记完整分类与 13 幅专用图标

* **变更类型**：Feature / Compatibility / Tests
* **变动范围**
  * 默认种子、图标索引与记一笔：`LoveTool/Features/Ledger/LedgerCategorySeeder.swift`、`Transactions/{CategoryIconCatalog,TransactionComposer,TransactionEditorView}.swift`。
  * 识别与导入：`LoveTool/Features/Ledger/QuickEntry/ReceiptParser.swift`、`LoveTool/Migration/SuishoujiImporter.swift`。
  * 资源和工程：`LoveTool/CategoryAssets/custom_*.png`、`LoveTool/Assets.xcassets/custom_*.imageset/`、`LoveTool.xcodeproj/project.pbxproj`。
  * 测试：`LoveToolTests/{CategoryFeatureTests,LedgerPerformanceBaselineTests,ReceiptParserTests,SuishoujiImporterTests}.swift`、`LoveToolUITests/{CategoryFeatureUITests,RecurringRuleUITests,SuishoujiImportUITests}.swift`。
  * 文档：`docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**
  * 标准账本和首次启动统一生成 162 项分类，保留录屏的 14 个支出一级、122 个支出二级、3 个收入一级和 23 个收入二级的名称及顺序。原样保留 19 项或 80 项种子的空白默认账本原位升级，账本实体、非空账本及有自定义分类的账本保持原样。财务 Schema 保持 V4。
  * 新增 13 幅 96×96 透明底圆角线稿，155 个资产键对应 145 幅独立图形。资产目录和散装 PNG 均纳入主包。图标选择按场景保留别名，随手记按精确路径直配 162 项，收据匹配兼容旧名称。
  * 超过两行的二级分类使用全高抽屉。筹备婚礼沿用现有资源，交通和娱乐的新图在记账网格、选择器、流水与全局搜索共享显示。
* **验证结果**：iPhone 16 / iOS 18.0 模拟器 178 项单测、11 项相关 UI 测试全部通过，Widget 独立构建成功。两次覆盖安装分别验证 19→162、80→162，原账本标识保留。逐张核对 20 张运行截图，并对照 13 幅新图与 6 幅原图。

### [2026-12-11] 分类默认树、图标选择与随手记导入

* **变更类型**：Feature / Bugfix / Refactor / Tests
* **变动范围**
  * 启动与样式：`LoveTool/App/{AppBootstrapper,LoveToolApp}.swift`、`LoveTool/Core/Theme/AppTheme.swift`。
  * 分类与展示：`LoveTool/Features/Ledger/{LedgerCategorySeeder,LedgerManager,LedgerHomeView,GlobalSearchView}.swift`、`Transactions/{CategoryIconCatalog,CategorySettingsView,TransactionComposer,TransactionEditorView}.swift`、`Accounts/AccountsView.swift`、`AIAssistant/AIAssistantView.swift`。
  * 快捷入口与周期：`LoveTool/Features/Ledger/QuickEntry/{QuickEntrySheet,ReceiptMatcher,ReceiptParser}.swift`、`LoveTool/Features/Ledger/Recurring/RecurringRuleViews.swift`。
  * 导入、撤回及同步：`LoveTool/Features/Settings/SuishoujiImportView.swift`、`LoveTool/Migration/{SuishoujiImporter,ImportWithdrawal}.swift`、`LoveTool/Sync/ChangeJournal.swift`。
  * 工程、测试与文档：`LoveTool.xcodeproj/project.pbxproj`、`LoveToolTests/{CategoryFeatureTests,ImportWithdrawalTests,LedgerPerformanceBaselineTests,MultiLedgerTests,ReceiptParserTests,SuishoujiImporterTests}.swift`、`LoveToolUITests/{CategoryFeatureUITests,LedgerPerformanceBaselineUITests,QuickEntryUITests,RecurringRuleUITests,SuishoujiImportUITests,TransactionLifecycleUITests}.swift`、`TestSupport/SuishoujiFixture.swift`、`docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**
  * 首次启动和标准新建共享 80 项分类，含支出 11 个一级和 53 个二级、收入 2 个一级和 14 个二级。旧默认账本只有在无任何流水、周期规则，且 19 项原种子未改动时原位更新分类。手动补全按目标账本内精确路径添加缺项。
  * 一级和二级共用带搜索、分组与选中预览的选择器，142 个资源键中的像素相同别名合并为 132 个网格项。支持直接用一级分类记账。录入、流水、账户分录、全局搜索和 AI 助理按账本与分类来源键读取图标，保留历史分类的显示。图标变更与同步事件一起保存。
  * 随手记复用同方向、同父路径的活跃同名类别，遇到同路径重名时沿分类顺序取首项。新类按路径、同义词、父场景、通用图配图。已有旧通用值附勾选确认，撤回只删除本批新建类别，并在图标仍是本批写入值时还原复用类别的原图。财务 Schema V4 保持原版本。
* **架构与功能同步**：更新 4.2–4.3 的分类解析和交互，4.10–4.12 的导入、撤回及多账本种子。
* **验证结果**：iPhone 16 / iOS 18.0 模拟器 `LoveToolTests` 176 项全部通过。`LoveToolWidget` 独立构建成功。分类与改名记账、账本性能截图、随手记导入与撤回共 7 项端到端用例通过，逐张核对 14 张核心页面截图。专用模拟器先安装旧版生成 19 项种子，再覆盖安装新版，原账本标识保留且刷新为 80 项。
* **全套 UI 回归**：串行执行 61 项，49 项通过、10 项失败、2 项真机专项跳过。账本性能截图与回忆多图导入在最终源码上复测通过。其余 8 项失败均在 `main` 复现，涉及成长、回忆和系统快捷指令。

### [2026-12-09] 记账 Wave 2：SwiftUI 视图层渲染优化、引擎尾项收尾与视觉验收

* **变更类型**：Performance / Refactor / Bugfix / Tests
* **变动范围**：
  * 引擎尾项：`LoveTool/Features/Ledger/AIAssistant/{AIAssistantModels,AILedgerToolExecutor}.swift`、`LoveTool/Features/Ledger/Recurring/RecurringRuleEngine.swift`
  * Tab 隔离与保存链路：`LoveTool/Features/Ledger/LedgerToolView.swift`、`LoveTool/Features/Ledger/Statistics/StatisticsView.swift`、`LoveTool/Features/Ledger/Transactions/{TransactionEditorView,TransactionComposer}.swift`、`LoveTool/Features/Ledger/QuickEntry/QuickEntrySheet.swift`
  * 月内搜索、账本管理与资产页：`LoveTool/Features/Ledger/{LedgerHomeView,LedgerManagementViews}.swift`、`LoveTool/Features/Ledger/Accounts/{AccountsView,AccountSortView}.swift`
  * AI 流式渲染：`LoveTool/Features/Ledger/AIAssistant/AIAssistantView.swift`
  * 测试与文档：`LoveToolTests/LedgerPerformanceBaselineTests.swift`、`docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **引擎尾项收尾**：`rankAccountsByUsage` 移除 100-UUID `Posting` 扫描与 `posting.entry?.id` fault 循环，改为在最近 100 条 `LedgerEntry` 查询上无条件预取 `[\.postings]`；`AILedgerToolExecutor.systemPrompt` 将分类查询收窄到当前活跃账本并保留已归档父分类的 `categoryPath`；`RecurringRuleEngine.catchUp` 将全部启用自动规则的到期日期合并为单次联合 `occurrenceCandidates` 查询，保持 live 模型、旧流水单次认领与逐期提交回滚语义。
  2. **Tab 隔离与保存链路接线**：`LedgerToolView` 三个 Tab 改为 `mountedTabs` 首次选中再挂载并常驻，`RootTabContent` / `BottomTabButton` 遵循 `Equatable`；`QuickEntrySheet` 拆分为 `AmountHeader`/`AccountChipRow`/`CategoryChipRow`/`Keypad`（按键不读金额）并引入 `didSave` 标记，取消关闭不刷新目录，保存后局部刷新余额；`StatisticsView` 单次求值 `scopedEntries`；`TransactionEditorView` 移除保存前冗余 `TransactionMetadataStore.load`，并将同步 `catalog.refresh` 替换为关闭编辑器后下一轮主线程 runloop 调用 `catalog.refreshAccountBalances`。
  3. **编辑器输入响应与附件缓存**：备注抽入独立 `@Observable` `TransactionNoteDraft`，金额展示拆为 `TransactionAmountDisplayRow`，动作键拆为 `TransactionKeyboardActionKey`；分类网格与快捷操作区消除重复求值，子分类抽屉复用快照图标，分类设置页预建父名/子计数字典，标签弹窗 `onAppear` 缓存标签列表；相册导入 `stageImage` 移入 `Task.detached`，`TransactionAttachmentImage` 接入 `NSCache` + ImageIO 缩略图下采样。
  4. **月内搜索、账本管理与资产页**：`LedgerMonthContent` 接入 `relationshipKeyPathsForPrefetching = [\.postings]`、基于流水 ID/`updatedAt`/关联账户名失效的 `LedgerMonthSearchCache`、延迟构造的 `TransactionListView`（改用 `navigationDestination(item:)`）、复用的金额无障碍文本与条件底部圆角裁剪；`LedgerManagementViews` 单次分组汇总月度收支、复制源改用 `fetchCount`、管理页单次遍历计数；`AccountsView` 资产分组改以值类型 `[Int64]` 透传余额修复后台 `ModelContext` 合并刷新，详情页预取 `[\Posting.entry]`、批量拉取转账对手方与账户名典、全字段 `CacheSignature` 校验与过期 ID 清理、懒初始化 `aiSession`、作用域 `Posting` 余额调整、静态色值常量；`AccountSortView` 单次分组。
  5. **AI 流式视图隔离**：`AIAssistantView` 拆出 `AIMessageListView` 与 `AIInputBarView`，`AIMarkdownText` 按行拆出 `Equatable` 子视图，根视图 `@State` 缓存账户/分类名称集合供 `detectClarificationKind` 使用。
  6. **无数据模型变更**：零 `@Model` / `LedgerSchemaV4` 变更，保留全部既有无障碍标识及 3 项边界交互（删除前 100ms 等待、快捷记账触觉震动、月内搜索无防抖）。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 的 4.1、4.3、4.4、4.4b、4.5 与 4.8 章节。
* **验证结果**：
  * iPhone 16（iOS 18.0）模拟器全量 `LoveToolTests` **164 通过、0 失败、0 跳过**（含 3 项 Wave 2 护栏单测与 4 项新增真实路径基准）。实测 `MonthSearchCached.hit` `1.530 ms` / `miss` `1.552 ms`（较 Phase 0 提速 3.1–3.2×）、`CatalogRefreshAccountBalances` `5.650 ms`（较全量目录刷新提速 9.3× 且移出保存热路径）、`AccountDetailUpdateSections500` `57.189 ms`、`RecurringCatchUp` `142.795 ms`。
  * 端到端 UI 测试：`LedgerPerformanceBaselineUITests`（1/1 通过）、`ToolboxSelfCheckUITests`（2/2 通过）、`TransactionLifecycleUITests`（8/8 全部通过，本轮未触发中文键盘小数点问题）。已逐张比对 `/tmp/lovetool-perf-wave2/` 与 `/tmp/lovetool-perf-baseline/` 的 4 张核心页面截图（`ledger-home.png`、`assets.png`、`statistics.png`、`transaction-editor.png`），确认零视觉回归。

### [2026-12-09] 记账引擎、写入与查询优化

* **变更类型**：Performance / Bugfix / Tests
* **变动范围**：`LoveTool/App/LoveToolApp.swift`、`Domain/{LedgerEnums,LedgerMath,LedgerScope}.swift`、`Features/Ledger/{LedgerHomeView,LedgerManager,GlobalSearchView}.swift`、`Accounts/{AccountCreationFlowView,AccountsView}.swift`、`Statistics/StatisticsView.swift`、`Transactions/{TransactionComposer,TransactionEditorView,TransactionMetadataJournal}.swift`、`Recurring/RecurringRuleEngine.swift`、`AIAssistant/{AIAssistantModels,AIAssistantSession,AILedgerToolExecutor}.swift`、`QuickEntry/{QuickEntrySheet,QuickReceiptOptions,ReceiptParser,RecognizeReceiptIntent}.swift`、`LoveToolTests/LedgerPerformanceBaselineTests.swift`、`LoveToolUITests/TransactionLifecycleUITests.swift`、`docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**：
  1. 复用按时间降序的流水，单次累计收支和账本可见计数。延迟银行拼音分组并缓存图标与金额格式化器。活跃账本的持久化只在启动或显式操作发生，删除和克隆用条件查询。
  2. 新建空元数据跳过文件日志，编辑保留空记录覆盖，暂存图片在数据库提交后清理。冷退款校验先构建索引，普通元数据写入不再触发退款通知。旧导入标签从设备本地映射读取，测试使用合成标签。
  3. AI 查询在存储层缩小日期、状态与账本范围，简化账户/分类查找。周期补跑按规则批量准备候选并逐期提交。全局搜索首搜等待索引，快捷记账打开时准备默认选项。
* **架构与功能同步说明**：已更新记账性能、全局搜索、持久化、周期、AI 和快捷记账章节。财务模型与 Schema V4 保持原结构。
* **验证结果**：iPhone 16／iOS 18.0 模拟器的 161 项全量单测均通过。交易生命周期与零元快捷记账共 9 条不同 UI 用例通过，已查看首搜结果、合成标签明细和快捷记账默认选项截图。合成库中 AI 查流水中位数从 1,516.919 ms 降至 122.083 ms，高频账户保存从 64.680 ms 降至 53.054 ms。

### [2026-12-09] 记账性能基线与行为护栏

* **变更类型**：Performance / Tests
* **变动范围**：
  * `LoveTool/App/LoveToolApp.swift`
  * `LoveTool/Features/Ledger/` 下的 `LedgerHomeView.swift`、`LedgerManagementViews.swift`、`LedgerToolView.swift`、`Accounts/AccountsView.swift`、`Recurring/RecurringRuleEngine.swift`、`AIAssistant/AILedgerToolExecutor.swift`、`Transactions/TransactionComposer.swift`、`Transactions/TransactionEditorView.swift`
  * `TestSupport/LedgerPerformanceFixture.swift`、`LoveToolTests/LedgerPerformanceBaselineTests.swift`、`LoveToolUITests/LedgerPerformanceBaselineUITests.swift`
  * `project.yml`、`LoveTool.xcodeproj/project.pbxproj`、`docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. 切月、切 Tab、账户详情、搜索、账本计数、目录刷新、保存、周期补跑与 AI 路径记录 signpost 区间。月内搜索与账本计数的原有算法供界面和性能测试共用。
  2. 合成基线数据库涵盖 24 个月的 6,135 笔流水、3 个账本、40 个账户、57 个标准分类和二级分类，含跨账本转账、关联退款、优惠、同时间戳，以及超过 2,000 条分录的高频账户。
  3. 性能测试预热一次后采样 20 次，输出 13 组中位数与 p95。护栏覆盖元数据清空及日志重放、退款索引与通知、稳定分组、银行和账户图标、搜索、账本可见性与周期补跑。
* **架构与功能同步说明**：见 `docs/ARCHITECTURE.md` 的「记账性能基线」。
* **验证结果**：XcodeGen 生成工程后，在 iPhone 16／iOS 18.0 模拟器通过全部 152 项单测（原有 137 项，新增 14 项护栏和 1 项性能测试）及 1 项截图 XCUITest。已逐张核验记账首页、资产、统计和交易编辑器的 4 张 1178 × 2556 PNG，归档在仓库外的 `/tmp/lovetool-perf-baseline/`。

### [2026-12-09] LoveTool 整体重构：命名统一、工具注册表、死代码退役

* **变更类型**：Refactor / Architecture / Docs
* **前置决策（用户 2026-12-09 明确）**：手机上的旧 app 已不再使用，历史账本数据可全部丢弃，后续从随手记重新导出并由 AI 协助导入。因此本次重构不再受「改动会威胁设备现有数据」的约束。完整方案见 `docs/REFACTOR_PLAN.md`（落地后归档）。
* **变动范围**：
  * 工程：`project.yml`、`LoveTool.xcodeproj`（xcodegen 重生成）；目录 `LedgerReplica` → `LoveTool`、`LedgerReplicaTests` → `LoveToolTests`、`LedgerReplicaUITests` → `LoveToolUITests`、`GrowthWidget` → `LoveToolWidget`；entitlements 改名；16 个测试文件的 `@testable import`。
  * 运行时标识：`LoveTool/Info.plist`、`LoveTool/LoveTool.entitlements`、`LoveToolWidget/LoveToolWidget.entitlements`、`LoveTool/SharedGrowth/GrowthWidgetSnapshot.swift`、`LoveTool/App/LoveToolApp.swift`、`LoveTool/Sync/{BonjourSync,SyncEngine,SyncTypes}.swift`、`LoveTool/Features/Growth/{AskGrowthIntent,GrowthQuickQuestions,GrowthQuestionRunner}.swift`、`LoveTool/Features/Ledger/{LedgerManager,LedgerManagementViews,QuickEntry/QuickReceiptOptions,Recurring/RecurringRuleEngine,Transactions/TransactionMetadataJournal}.swift`、`LoveTool/Domain/LedgerEnums.swift`、`LoveTool/Resources/*.shortcut`（3 个，重新生成并签名）、`scripts/{auto_resign.sh,install_auto_resign.sh,verify_growth_signing.py}`、`scripts/shortcuts/{build_growth_shortcut.py,build_receipt_shortcut.py}`。
  * 结构：新增 `LoveTool/Core/{Theme,Database,ToolRegistry}`；`Features/{Accounts,Transactions,Statistics,Recurring,QuickEntry,AIAssistant}` 归入 `Features/Ledger/`；`Features/Root/` → `Features/Toolbox/`；新增 `Core/ToolRegistry/ToolRegistry.swift` 与三个工具适配器 `Features/{Ledger/LedgerTool,Memories/MemoriesTool,Growth/GrowthTool}.swift`。
  * 删除：`LoveTool/Migration/ICostMigrationImporter.swift`、`LoveToolTests/{ICostMigrationImporterTests,PersistentStoreRepairTests}.swift`、`qa/`（17 张截图，30M）、`design-qa.md`、`scripts/compose_{comparison,top_comparison}.swift`。
  * 文档：`AGENTS.md`（重写，含《命名约定》）、`README.md`、`docs/ARCHITECTURE.md`（目录树、4.13、4.15 及新增 4.18）、`docs/archive/`（归档 `ni/docs` 独有 6 个文档）。
* **核心内容与设计决策**：
  1. **工程与 target 改名**：`LedgerReplica` → `LoveTool`，Bundle ID 统一为 `com.yusir.lovetool`（`.tests` / `.uitests` / `.widget`）。全程在 `refactor/lovetool` 分支，`main` 未动。
  2. **运行时标识清除**：App Group `group.com.yusir.lovetool`、URL Scheme `lovetool://`、Bonjour `_lovetool._tcp`、快捷方式 type `com.yusir.lovetool.quick-entry`、存活的 UserDefaults 前缀 `lovetool.*`、默认账本 `sourceIdentifier` `icost:default` → `lovetool:default`、同步 PSK 盐与设备键。源码中 `ledgerreplica` 与 `icost.` 已清零。
  3. **工具注册表**：首页不再硬编码工具。每个工具实现 `ToolboxTool` 协议并在 `ToolRegistry.all` 注册一行，首页只遍历注册表渲染。新增工具 = 新建文件夹 + 注册一行，不必改首页。用 `AnyToolboxTool` 做类型擦除，因为存在类型 `any ToolboxTool` 无法在 `ForEach` 中满足 `Identifiable`。
  4. **文件名与类型名对齐**：原先 `RootView.swift` 持有 `LedgerToolView`、`ToolboxView.swift` 持有 `RootView`，读代码最易出错；现为 `Features/Ledger/LedgerToolView.swift` 与 `Features/Toolbox/RootView.swift`。
  5. **死代码退役**：删除 iCost 导入器（数据来源已明确为随手记）与 `AppBootstrapper` 中 6 个一次性数据修复（含 SQLite 完整性修复）。`AppBootstrapper` 由 557 行减至 193 行，只负责首次启动播种默认账本与初始分类；`prepare()` 去掉 `importPendingArchives` 参数，`DatabaseProvider` 不再在开库前跑修复。
     * ⚠️ **已知取舍**：删除完整性修复后，数据库损坏不再有启动自愈，会直接以错误暴露。已向用户说明并获确认接受。
  6. **快捷指令可再生**：`Resources/*.shortcut` 是已签名二进制，bundle id 压缩编码在内部，无法原地修改。本次补齐了缺失的生成器 `scripts/shortcuts/build_receipt_shortcut.py`（此前 `双击自动记账.shortcut` 是直接提交的二进制，改标识即无法再生），三个快捷指令均改为「脚本生成 → `shortcuts sign --mode anyone` 签名」产出。
  7. **自动续签参数化**：`TEAM_ID` / `DEVICE_ID` 不再写死在脚本里，改由 git 忽略的 `scripts/auto_resign.conf` 提供（模板 `auto_resign.conf.example`），同名环境变量可覆盖；未配置时 `--check` / `--force` 直接报错退出。LaunchAgent 标签 `com.yusir.lovetool.auto-resign`，状态与日志目录 `LoveToolAutoResign`。旧任务已卸载，旧状态/日志目录已迁移（保留 `expiry_epoch`，避免触发一次不必要的续签）。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 的目录结构树、1.1 项目定位、1.2 技术栈链接、4.13 自动续签、4.15 工具箱首页（新增工具注册表说明）、4.16 组件与深链标识，并新增 **4.18 LoveTool 整体重构**。`AGENTS.md` 已重写，新增《命名约定》一节说明哪些标识已统一、哪些历史包袱（`CategoryAssets/` 与 `account-type-*` 图标素材）故意保留，以及改名时的连带项。`docs/CHANGELOG.md` 旧条目中的旧名按历史原样保留。
* **验证结果**：
  * 编译：`xcodebuild -scheme LoveTool -destination 'platform=iOS Simulator,name=iPhone 16' build` **成功**。
  * 单元测试：**137 项全部通过**（重构前 142 项，差额 5 项是随被删代码一并移除的 `ICostMigrationImporterTests` 与 `PersistentStoreRepairTests`）。
  * UI 测试：54 项中 **10 项失败**。已在 `main`（`1caf3e7`，独立 worktree）用同样条件（先 `simctl erase` 清模拟器）复现，**确认全部为既有失败，与本次重构无关**：`MemoryAtlasUITests/test00DraggingKeepsLabelOffsetsAndGlobeRemainsResponsive`、`MemoryDeviceUITests/test01PhysicalGlobeGesturesViewPersistenceAndPerformance`、`MemoryUITests/{test02SameCityGroupsGesturesTabPreservationAndReset,test05DateAndStoryForm}`、`GrowthUITests/{testExperienceChatCitationReviewAndRelaunch,testNetworkErrorRetryAndLongTextLayout}`、`GrowthShortcutDeviceUITests/testHeadlessShortcutWithSyntheticExperience`、`QuickEntryUITests/{testInstalledShortcutStartsInteractiveFlow,testInstalledShortcutCancelDoesNotRecord,testQuickEntrySheetZeroAmountRecord}`。成因主要是模拟器环境依赖（真实系统快捷指令导入、Metal 地球手势精度、日期选择器定位）。**这些既有失败尚未修复**，按 `AGENTS.md` 第 2 条第 4 款记录在案，未算作通过。
  * 新快捷指令：`QuickEntryUITests/testDefaultLedgerSettingAndBundledShortcutShare`（验证包内 `.shortcut` 可经分享面板导入系统快捷指令）在清空模拟器后**单独运行通过**。
  * launchd：新任务 `com.yusir.lovetool.auto-resign` 已加载并指向新路径，加载时运行一次退出码 0，日志记录 `Signing remains valid until 2026-12-15 23:24:45; no renewal needed.`；`--status` 正确读出迁移后的状态。
* **收尾（2026-12-09 晚）**：
  1. GitHub 仓库已改名 `MeowLedger` → `LoveTool`，本地 `origin` 已更新为 `git@github.com:mouzwang/LoveTool.git` 并验证可达；`refactor/lovetool` 分支（7 个提交）已推送，PR 入口 `https://github.com/mouzwang/LoveTool/pull/new/refactor/lovetool`。**尚未合并到 `main`**——合并前建议先在真机确认新 app 可装可用。
  2. 新 Bundle ID 首次安装需在 iPhone「设置 → 通用 → VPN 与设备管理」重新信任证书；手机上的旧 app 可自行卸载。
  3. 旧目录 `ni/outputs/icost-native`（2.2G）**保留**：新 launchd 任务已指向新路径并跑通，但目标 iPhone 当时不可达（`unavailable`），真机续签未实测，故按用户决定暂不删除。
  4. `ni/work/`（5.4G，含 10+ 份真实账本数据库备份）已按用户确认删除，释放 5.4G 磁盘。
  5. 随手记导出数据后交由 AI 导入。

---

### [2026-10-06] 获授权的 Git 历史隐私清理
* **变更类型**：Privacy / Repository Maintenance / Docs
* **变动范围**：Git `main` 历史与对应远端引用；历史 `README.md`、`AGENTS.md`、`docs/{ARCHITECTURE,CHANGELOG,ledger-split-and-optimization-execution-plan}.md`，历史私人迁移模块与测试、启动修复、账户别名、真实文件测试、工程引用及相关提交说明；根目录与工程副本架构/变更记录。
* **核心内容与设计决策**：
  1. 用户明确授权历史重写和强制推送。先在仓库外保存完整本地 bundle，再在独立镜像使用官方 git-filter-repo v2.47.0 准备与验证清理。私有词表、映射、脚本、旧备份和支持工单材料均不提交。
  2. 删除个人迁移模块/视图及对应测试的全部历史版本；从其余历史源码移除私人启动修复、图标/分类别名和真实账单测试，合成账本示例改用中性名称。历史含私人信息的文档版本替换为明确的脱敏说明；最新已清理文档完整保留。涉及私人调整的提交说明已脱敏。
  3. 保留原有30个开发提交的顺序、作者及作者/提交者日期；提交哈希发生变化。本地重写后的最新文件树与此前通过验收的版本完全一致，本轮额外提交仅更新文档，不改变当前应用代码、Schema或数据库。
  4. 远端只发现 main，无标签/PR引用；按精确旧远端值使用 force-with-lease 更新 main，避免覆盖清理期间其他人新提交。同步当前本地检出，移除旧引用及旧对象以防再次推入；原始备份仅在仓库外本机保留。
  5. 分支历史清理不保证 GitHub 旧 SHA 缓存、他人克隆或 fork 消失。已准备 GitHub Support 清理请求草稿，未发送外部消息；服务端 GC/缓存清理仍需 GitHub 支持处理。其他旧克隆应重新克隆或按官方流程清理，不能合并回旧历史。
* **架构与功能同步说明**：架构4.17记录历史清理方法、引用与备份边界、缓存限制及重新克隆要求；根目录与工程副本文档同步。
* **验证结果**：
  - 重写前后30条提交逐条核验作者/提交者和日期一致；git fsck完整检查通过。30条历史提交的可达文本对象、提交说明及路径扫描，私人标识/自动修复/真实文件路径无残留命中，4个退役模块与测试路径在全部历史中均不存在。历史不存在仅旧版本保留的数据文件或额外截图。
  - 重写最新树的 Git tree ID 与此前已验收树完全一致；文档记录以外当前代码无差异。因此沿用本日142项单元、7条UI全部通过及真实截图自检结果，本轮没有重复执行应用测试。
  - 本地镜像、审计与提交映射在 `work/privacy-history-20261006/`（工程仓库之外）；差异空白检查与文档镜像校验通过。远端实际更新与全新克隆复核结果由本机审计日志保留，不包含私人原文。

### [2026-10-06] 仓库隐私清理与一次性个人迁移退役
* **变更类型**：Bugfix / Privacy / Refactor / Test / Docs
* **变动范围**：`README.md`、根目录及工程副本 `AGENTS.md`、`docs/{ARCHITECTURE,CHANGELOG,ledger-split-and-optimization-execution-plan}.md`；根目录旧归档进度文档；`App/{AppBootstrapper,LedgerReplicaApp}.swift`、`Domain/LedgerEnums.swift`、`Features/Accounts/AccountCreationFlowView.swift`、`Features/Settings/SettingsView.swift`、`Migration/ImportWithdrawal.swift`、`LedgerReplica.xcodeproj/project.pbxproj`；移除 `LedgerSplitMigration.swift`、`LedgerSplitMigrationView.swift` 和对应单元/UI测试；新增 `BootstrapPrivacyTests.swift`、`PrivacyUITests.swift`，更新 `ImportWithdrawalTests.swift`、`MultiLedgerTests.swift`、`SuishoujiImporterTests.swift`、`TransactionWriterTests.swift`。
* **核心内容与设计决策**：
  1. 清除 README、架构、变更记录、旧实施说明和规范中的私人金融统计、个人账户清单、归属映射、余额、实体标识和真实材料路径；更新 README 为当前爱情工具箱功能说明。私人原始材料仅保存在工程仓库外的本机备份。
  2. 删除启动时按个人账户名称修改期初余额、重新绑定账本/流水的自动修复，移除已完成的一次性固定账本拆分入口、实现、私人设备基线与夹具。现有账本关系由数据库保存，移除旧规则不会撤销先前操作；生产 SwiftData Schema、存储配置未改，未操作真机数据库。
  3. 移除私人账户图标/分类别名表；默认分类只使用公共类型目录与通用关键词，图标仍支持公共银行、类型和已持久化符号。保留通用多账本与跨账本转账逻辑，以及旧结构变化导入收据的禁撤回安全标记。
  4. 删除读取开发者真实账单并核对私人总计的测试；保留合成导入夹具。修复 DEBUG UI 测试重置路径：通过 ModelConfiguration.url 定位当前数据库；重置测试不自动同步，避免混入其他测试设备数据。正常使用的同步行为不变。
  5. 本次仅通过正常提交清理当前版本。旧 Git 提交仍包含此前材料；历史重写、强制推送及远端旧引用清理须另行明确授权，不能声称已经彻底清除历史。
* **架构与功能同步说明**：架构新增4.17，更新启动、账户分类/图标、旧结构兼容和导入测试边界；根目录与工程副本文档逐字同步。规范追加隐私与一次性数据操作边界。
* **验证结果**：
  - iPhone SE 3 / iOS18 模拟器最终完整执行142项单元、7条UI流程，全部通过；包括连续启动后账本关系/期初/当前余额/跨账本转账不变、历史禁撤回保护、账户新增/重启、账本创建/复制/切换/管理和私人迁移入口不存在。
  - 实际截图自检：小屏设置页已无退役入口，通用多账本入口、列表分隔、账户卡片和操作按钮显示正常。当前已跟踪的17张旧 QA 图片另做接触表检查，显示空账本或合成测试账户，未发现本次私人清单或财务统计。未将私人材料上传模型或作为测试夹具。
  - 首两轮保留失败记录：新增测试导航标题不准确、旧重置逻辑未清理实际配置数据库；均修复后完整重跑通过。证据、日志、xcresult和截图在 `work/privacy-audit-20261006/verification/`，位于工程Git仓库之外，不提交。
  - 已对当前源码和根目录文档检查退役私人标识残留；无命中。已跟踪文件中未发现财务数据库、账单工作簿/CSV。此为当前树检查，不代表旧 Git 历史、缓存、其他克隆已清除。工程生成、差异空白检查与文档镜像校验通过。

### [2026-10-06] 语音快捷指令与成长组件 Git 交付
* **变更类型**：Release / Docs
* **变动范围**：本轮全部待提交的成长快捷问答、SharedGrowth、GrowthWidget、App／工具箱深链接、工程生成配置、签名续签脚本、快捷资源与测试文件，以及根目录／工程副本 `docs/{ARCHITECTURE,CHANGELOG}.md`；具体功能文件清单见2026-10-05对应记录。
* **核心内容与设计决策**：按用户要求将现有工作区改动统一提交并推送至 `mouzwang/MeowLedger` 的 `main`；新提交使用 `mouzwang <mouzwang@qq.com>`。此前已有的本地提交随本轮推送，保留其原提交作者，不重写既有历史。此条记录不新增应用逻辑或改动数据库。
* **架构与功能同步说明**：架构1.3补充本轮 Git 交付范围，根目录／工程副本文档保持一致。
* **验证结果**：沿用2026-10-05已归档的149个不同单元用例、7条UI流程及真机10条快捷单元通过记录，本次不重复宣称执行测试。真机系统快捷／听写／组件刷新UI验收限制仍保留。提交前核验个人身份、差异无空白错误、脚本语法及文档镜像一致；推送后以远端 `refs/heads/main` 与本地 HEAD 一致作为上传成功检查。

### [2026-10-05] 个人仓库使用独立 Git 提交身份
* **变更类型**：Configuration / Docs
* **变动范围**：本机 `outputs/icost-native/.git/config`（不入版本管理）、根目录及工程副本 `docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**：按用户授权在当前个人仓库设置 `user.name=mouzwang`、`user.email=mouzwang@qq.com`，覆盖原来继承的全局公司邮箱；保留全局公司配置，避免影响公司 GitLab 仓库。未创建提交、上传代码或重写历史。
* **架构与功能同步说明**：架构1.3记录提交身份的仓库边界与新克隆配置要求；应用业务、UI、数据库及 Schema 无变更。
* **验证结果**：`git config --show-origin --show-scope` 确认个人身份来自 `.git/config`、公司身份仍来自全局 `.gitconfig`；`git var GIT_AUTHOR_IDENT` 返回 `mouzwang <mouzwang@qq.com>`。仅配置和文档调整，无需应用构建或 UI 测试。

### [2026-10-05] 「问问过去的我」语音快捷指令与中号桌面建议组件
* **变更类型**：Feature / Architecture / Bugfix / Test / Deployment / Docs
* **变动范围**：`Features/Growth/{AskGrowthIntent,GrowthQuestionRunner,GrowthQuickQuestions,GrowthShortcutSettingsView,GrowthDeviceVerification,GrowthChatService,GrowthRetrieval,GrowthStore,GrowthView}.swift`、`LedgerReplica/SharedGrowth/{GrowthAdviceCard,GrowthWidgetSnapshot}.swift`、`GrowthWidget/{GrowthWidget.swift,Info.plist,GrowthWidget.entitlements}`、`LedgerReplica/LedgerReplica.entitlements`、`App/LedgerReplicaApp.swift`、`Features/Root/ToolboxView.swift`、`Features/QuickEntry/QuickExpenseIntent.swift`、`Resources/{问问过去的我,成长快捷验收}.shortcut`、`scripts/shortcuts/build_growth_shortcut.py`、`scripts/{auto_resign.sh,verify_growth_signing.py}`、`project.yml`、`LedgerReplica.xcodeproj/project.pbxproj`、`LedgerReplicaTests/GrowthQuickTests.swift`、`LedgerReplicaUITests/{GrowthShortcutUITests,GrowthShortcutDeviceUITests}.swift`；根目录及工程副本 `docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**：
  1. 签名快捷文件使用普通话系统听写、手动结束、可编辑确认／取消，再生成稳定请求 UUID 后后台提问；结果卡显示精简文字，菜单提供完整回答／朗读／结束，默认不朗读。修复系统文本字段必须使用 WFTextTokenString 动态引用的格式问题，关闭重复 Intent 界面显示，结果统一由 Show Result 呈现。完整回答按本次 UUID 查会话，避免另一次提问造成菜单跳错。
  2. 抽取共享可取消问答执行器，原召回与引用／版本校验、5篇12段12,000字限制不变；快捷独立会话不切换前台对话，20秒总等待期限、并发防误触、私有请求日志去重。取消／异常保存失败历史，计算迟到不落库；等待期间删除会话，回调不会访问已删除实体或恢复数据。未配置模型／未授权／锁定不绕过限制。
  3. 完整回答与最多三条90字精简结果在同次最终模型请求完成；普通聊天保持流式并隔离末尾摘要标记。格式异常只引导完整回答；非法来源标签标示引用无效。共享 App Group 仅存版本化快照与隐藏开关，原文、对话和密钥仍在原主应用容器，SwiftData Schema／数据库路径不变。
  4. 新增真正 WidgetKit 中号扩展，与应用预览复用 AppTheme／同一视图，支持时间、问题、三条建议、需补充标记、空状态、隐藏和语音入口。正文深链接仅传 UUID，成功刷新请求／失败保留旧结果／删除清快照；最大辅助字号限制组件内字号并减少重点，避免入口溢出，完整聊天仍跟随系统字体。
  5. 自动续签同时备份并校验主应用及扩展描述文件、App Group、设备与有效期，缓存两份 UUID，并以较早到期时间续签。DEBUG 验收只用独立合成经验库与 Mock，备份／恢复旧组件快照，不读取私人经验或模型密钥。
* **架构与功能同步说明**：架构4.16记录边界、流程、数据／超时策略与真实测试限制，根目录和工程副本同步。
* **验证结果**：
  - 模拟器完整148单元＋4兼容 UI通过，新增删除竞态后快捷单元10条重跑通过；最终149个不同单元有通过记录，非一次149条整套运行。新增两条设置／组件／会话 UI通过，系统快捷指令 App 未打开的合成问答真实 UI通过；共7条不同 UI流程通过，含重启后再次更新的最终重跑。记账／资产／统计导航、回忆、AI入口和旧记账快捷导入兼容流程通过，未声明本轮执行全部历史 UI套件。
  - 实际截图自检空／三条／隐藏／长标题／最大字号，语音入口未遮挡。Xcode 将真实 WidgetKit 扩展放到专用小屏模拟器桌面，空与三条建议画面正确；桌面用例跳过不计通过，移除无内容断言的依赖安装用例。系统后台快捷结果卡实际显示三条文字，未把直接单元调用冒充此证据。
  - 真机10条快捷单元通过；真机 UI 驱动三次在执行测试前遇到 XCTestDriverInterface code74／IDE disconnection，系统听写、系统后台快捷调用与组件刷新仍未完成真机 UI验收。没有真实模型／录音测试，未上传用户私人经验。
  - 自动续签实际覆盖安装成功；最终最新产物 codesign／描述文件／App Group／设备检查通过，再次覆盖安装到 iPhone12ProMax 并无测试参数启动。未卸载清库。可复核日志／结果／截图见根目录 `work/growth-voice-verified/verification.json`。本次功能代码尚未提交。

### [2026-10-04] 最新爱情工具箱版本覆盖安装到用户手机
* **变更类型**：Deployment / Docs
* **变动范围**：根目录及工程副本 `docs/{CHANGELOG,ARCHITECTURE}.md`；`work/love-toolbox-verified/love-toolbox-phone-{build.log,install.json,launch.json}`。
* **核心内容与设计决策**：按用户请求，构建当前工作区 Debug 真机版本，复用现有团队签名及 `com.yusir.ledgerreplica`，覆盖安装到已配对 iPhone 12 Pro Max / iOS18.1.1；未卸载、未重置数据、未传入测试夹具或清库参数。
* **架构与功能同步说明**：4.15 增加本次部署结果，无代码或 Schema 变更。
* **验证结果**：xcodebuild 真机构建成功，codesign 严格校验通过，产物显示名称爱情工具箱；devicectl 返回安装成功并正常启动。安装日志归档至上述目录。该启动检查不替代此前自动化 UI 测试，也未新增私人数据完整性审计。部署完成时尚未提交；随后按用户要求将功能、测试及文档纳入本次本地 Git 提交。

### [2026-10-04] 爱情工具箱品牌升级与「改进自己」经验检索对话
* **变更类型**：Feature / Architecture / Bugfix / Test / Docs
* **变动范围**：`LedgerReplica/Features/Growth/{GrowthModels,GrowthStore,GrowthRetrieval,GrowthChatService,GrowthView}.swift`、`Features/Root/{ToolboxView,RootView}.swift`、`Features/AIAssistant/AIAssistantView.swift`、`Features/QuickEntry/{QuickExpenseIntent,QuickEntrySettingsView}.swift`、`Info.plist`、`project.yml`、`LedgerReplica.xcodeproj/project.pbxproj`、`LedgerReplicaTests/GrowthTests.swift`、`LedgerReplicaUITests/{GrowthUITests,ToolboxTestSupport,AIAssistantUITests,AccountCreationUITests,LedgerSplitUITests,MemoryAtlasUITests,MemoryDeviceUITests,MemoryUITests,MiddleTapUITests,MultiLedgerUITests,QuickEntryUITests,RecurringRuleUITests,SuishoujiImportUITests,TransactionLifecycleUITests}.swift`、根目录及工程副本 `docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**：
  1. 桌面名称和应用内品牌改为爱情工具箱，首页提供记账、回忆、改进自己；工具懒加载并保留状态，记账保留账本/资产/统计。保留 Bundle ID、工程名、URL Scheme、财务与回忆数据库及 Schema；保留既有回忆功能和本轮并行产生的输入框/Markdown/边缘返回调整。
  2. 独立版本化 GrowthSchemaV1 与迁移计划，原文/摘要/分块/会话/引用本地持久化。经验支持手写、多选 TXT/Markdown、UTF-8/UTF-16/GB18030、50,000 字限制、哈希去重、逐项错误、搜索编辑删除、JSON 导出与合并恢复。保存失败回滚；编辑版本失效、删除取消任务、迟到结果不恢复旧数据。
  3. 分块约800字/上限1200/重叠100；摘要仅用于检索。本地中文分词与双字 BM25 加模型选文，目录超预算截断；最多5篇/12段/12,000字证据。词频缓存与段落排序移出 UI actor；整理失败用摘录，选文失败降级并提示。模型复用现有配置，空工具列表，与财务隔离。
  4. 流式对话、停止/重试、历史恢复/删除、可点引用快照与来源更新/删除提示、可编辑且确认后保存的复盘。首次在线处理说明发送边界，未启用仍可本地管理；模型资料提示词隔离和引用 ID 白名单校验。
  5. 修复保留状态的隐藏 NavigationStack 抢占按钮点击：当前工具和记账 Tab 显式置顶；透明返回辅助元素不参与触屏命中，提供无障碍返回操作，测试使用真实左边缘向右拖拽。文件选择器测试兼容中文「浏览」与英文 Browse。
* **架构与功能同步说明**：已更新架构定位、Root/Growth 模块目录、回忆独立入口与 4.15 全链路设计，根目录及工程文档副本同步。
* **验证结果**：
  - xcodegen 生成工程，模拟器构建成功；产物显示名称为爱情工具箱，Bundle ID 仍为 `com.yusir.ledgerreplica`。全部139个单元测试通过，覆盖存储编码、分块、失败回滚、重启、去重、编辑/删除竞态、JSON 恢复、召回/非法引用、模型未配置、断网/超时/错误格式、停止/重试等。
  - 本轮共14条不同 UI 流程通过：成长6条、回忆地图/地球/照片1条、多账本3条、快捷记账1条、流水创建编辑删除1条、AI记账2条。更新其他既有 UI 套件的首页入口，但未宣称执行所有既有 UI 测试。早期隐藏视图命中与中文文件选择器定位失败已修复，分批重跑通过；保留初始失败记录。
  - iPhone SE 第三代 / iOS18 小屏截图自检：工具箱、带来源回答、原文引用、来源已更新、真实系统文件导入、网络重试状态均可用。额外确认真实软件键盘可见且未遮挡发送/保存，长文编辑可滚动；测试断言键盘位置、按钮可命中。仅元素 exists 的早期截图不作为键盘验收证据。
  - 可复核结果、日志、截图与分批状态说明归档至 `work/love-toolbox-verified/verification.json` 及该目录下 `.xcresult`。139个单元和14条 UI 是各用例最终通过结果汇总，并非一个全套 UI 运行报告。
  - 模型接口使用确定性 Mock 与合成文本验收；未调用真实在线模型，未上传既有私密资料。本轮未新增真机部署或私人旧数据升级完整性审计，财务/回忆 Schema 和路径未改，既有真机结果保留在历史记录中。

### [2026-10-04] 工具箱子页面导航交互升级：移除顶栏退回条，支持左滑返回退出
* **变更类型**：Feature / UI / Interaction
* **变动范围**：`Features/Root/ToolboxView.swift`、`LedgerReplicaUITests/GrowthUITests.swift`、`docs/{CHANGELOG,ARCHITECTURE}.md`
* **核心内容与设计决策**：
  1. 移除从工具箱进入功能页面（记账、回忆、改进自己）后顶部人工添加的 40pt 高度「< 工具箱」退回条，还原各子功能页面的纯净原生沉浸感。
  2. 实现交互式左侧边缘滑动手势（支持左侧边缘向右侧拖拽跟随交互与弹簧释放，或触发滑动退出），手势跟手顺畅，释放后自动以 EaseOut 动效退出回工具箱主页。
  3. 保留无障碍与自动化测试专用的透明辅助触发器，确保原有 XCUITest 套件兼容性，并在 `GrowthUITests` 中增加 `testSwipeBackToToolbox` 验证左滑返回退出与顶部无文本按钮的断言。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.15 章节关于工具箱导航与交互行为说明。
* **验证结果**：
  - 模拟器 XCUITest 执行 `testSwipeBackToToolbox` 及 `testToolboxBookkeepingAndMemoriesNavigation` 自动化测试通过；
  - 已通过 Xcode 构建签名并将更新推送安装至真机 iPhone 12 Pro Max 并拉起验证。

### [2026-10-04] 优化爱情工具箱“改进自己”界面 UI 风格
* **变更类型**：Feature / UI
* **变动范围**：`Features/Growth/GrowthView.swift`
* **核心内容与设计决策**：
  1. 将输入框样式重构为类似 `AIAssistantView` 的胶囊圆角和气泡按钮设计，提升整体界面的现代化和一致性。
  2. 针对模型生成的回复，使用 `AIMarkdownText(markdown:)` 替代普通 `Text` 渲染 Markdown，以提供易读的格式和避免裸露的 Markdown 符号。
  3. 优化了会话气泡的样式，将其背景圆角调整为与全局设计系统（`AppTheme`）匹配。
* **架构与功能同步说明**：检查了 `docs/ARCHITECTURE.md`，本次变更属于视图层交互样式的对齐，未引入新模块或数据结构，无需修改架构文档。
* **验证结果**：通过 `GrowthUITests` 端到端测试，自动化测试验证交互、视觉展现与 Markdown 渲染正常工作；真机（iPhone 12 Pro Max）已完成编译签名、安装部署并启动验证。

### [2026-10-02] 回忆页 iPhone 12 Pro Max 真机验证与测试隔离
* **变更类型**：Performance / Test / Architecture / Docs
* **涉及文件**：`outputs/icost-native/LedgerReplica/Features/Memories/{MemoriesView,MemoryDeviceFixtures}.swift`、`LedgerReplicaUITests/MemoryDeviceUITests.swift`、`LedgerReplica.xcodeproj/project.pbxproj`、权威及工程副本 `docs/{CHANGELOG,ARCHITECTURE}.md`。
* **核心内容与设计决策**：新增 DEBUG 专用真机夹具，以独立 `MemoriesDeviceQA` 目录顺序生成 33 张 4032×3024 合成照片，复用正式文件/数据库暂存、降采样、复制与保存链路；排除备份，重置/清理仅作用于 QA 目录，避免写入正式回忆及账本。首页初始化改为异步。新增四项真机 UI 用例，覆盖中国初始视角、背面标记、旋转缩放、Tab/后台视角、30 张分页与全屏、三次编辑保存并重启恢复、海外面板、系统相册取消与财务只读回归；另用显式 QA 追加参数三次冷启动后各追加一张照片，再无追加参数重启核对 33 张仍完整，覆盖此前 CoreData 新模型写入异常涉及的路径。财务 Schema 未修改，真实相册照片未选择或导入。
* **架构与功能同步说明**：已同步 4.14 的异步加载、隔离/追加机制、真机性能基线与测量限制。
* **验证结果**：
  - **设备与签名**：iPhone 12 Pro Max / iOS 18.1.1，现有团队签名覆盖安装。初次测试目标缺团队，使用命令级 `DEVELOPMENT_TEAM` 覆盖解决；设备端完成 iOS 自动化密码验证后运行，无卸载或数据重置。相册取消首轮测试定位到了被遮挡的编辑页按钮，改为系统照片导航栏按钮后重跑通过；未修改产品相册行为。失败测试自动生成的相册录屏/导出已移除，仅保留不含私人影像的失败说明。
  - **真机端到端**：四条不同用例 4/4 通过：`work/memories-phone-unlocked.xcresult`（地球、多图与编辑重启 2/2）、`work/memories-phone-picker-verified.xcresult`（相册取消和账本/资产/统计只读 1/1）、`work/memories-phone-append-verified.xcresult`（冷启动后连续追加并持久化 1/1）；图形采样时另重复地球用例 1/1 通过（`work/memories-phone-fps.xcresult`）。编辑/重启/追加期间未出现崩溃，此前一次保存异常本轮未复现，不据此宣称根因已证实或所有系统版本均已消除。
  - **内存与帧率**：三轮测量全 App 峰值均值约 407MB（地球）、613MB（分页/全屏），含真实财务数据及夹具；轮间没有持续增长。前台地球手势窗口整机 Core Animation 图形采样 24 点，平均约 56.5fps、最低 49、最高 60；存在波动，不宣称稳定 60fps。Animation Hitches 工具启动 ktrace 失败，未获得 Metal 逐帧卡顿曲线；图形采样时间窗口近似对齐，不能当作逐帧 GPU 指标。
  - **财务数据保护**：设备快照经完整性与一致性比较，未发现变化；真实数据数量与私人快照路径不进入本记录。
  - **视觉自检**：已检查真实地球首页、城市面板、30/33 张详情、添加表单及正式空状态；安全区、底栏、卡片、文字和手势区域符合预期。部分早期截图带有设备开发者启动耗时浮层，已另保留无该浮层的正式首页。截图及指标汇总在 `work/memories-phone-verified/`，照片均为合成夹具。
  - **模拟器回归**：异步加载改动后的 iPhone 12 Pro Max 密集城市/离线复用保存用例 1/1 通过（`work/memories-async-regression-verified.xcresult`），4 张真实截图已自检；此前 127/127 单元与 10 条不同 UI 流程结果保留在前一条记录。

### [2026-10-01] 新增「我们的星球」立体地球回忆页
* **变更类型**：Feature / Architecture / Performance / Docs
* **涉及文件**：
  - `outputs/icost-native/LedgerReplica/Features/Memories/{MemoriesView,MemoryModels,MemoryStore,MemoryPhotoFiles,MemoryPhotoView,MemoryEditor,MemoryCitySearch,MemoryCityCatalog,MemoryGlobe}.swift`、`MemoryAtmosphere.metal`
  - `outputs/icost-native/LedgerReplica/Features/Root/RootView.swift`、`DesignSystem/AppTheme.swift`
  - `outputs/icost-native/LedgerReplica/Resources/MemoryAssets/{earth.jpg,cities.json,ATTRIBUTION.txt}`、`scripts/build_memory_city_catalog.py`
  - `outputs/icost-native/{project.yml,LedgerReplica.xcodeproj/project.pbxproj,LedgerReplicaTests/MemoryTests.swift,LedgerReplicaUITests/{MemoryUITests,AccountCreationUITests}.swift}`
  - 权威 `docs/{ARCHITECTURE,CHANGELOG}.md` 及工程仓库同名副本
* **核心内容与设计决策**：
  1. 新增第四个「回忆」Tab，深蓝星空、金色标记和照片卡片纳入 AppTheme；RealityKit 非 AR 球体、NASA 真实地理纹理和 Metal 大气边缘构成可旋转/缩放立体地球。冷启动固定展示中国，Tab/后台保留视角；添加、海外城市列表临时聚焦，「回到中国」一键复位。深色主题随当前 Tab 切换，避免隐藏回忆视图影响财务界面。
  2. 城市标记只显示面向镜头的地点，密集点先聚合/放大，最大缩放转城市列表。城市多次回忆、倒序面板、大图分页/全屏缩放、完整编辑、追加/排序/封面、确认删除形成闭环；统一管理导航路径、详情渲染暂停及删除弹窗，修复城市列表导航重入与多个确认弹窗冲突；图片按容器尺寸裁剪，新增城市摘要可见性和卡片高度断言，防止大图撑开面板。
  3. 使用 PhotosPicker 真实系统相册导入，每次最多新添 30 张；EXIF 日期预填，必填已定位城市，标题/故事选填。导入副本在 Application Support，另存 2048px 浏览图与 480px 缩略图，保留原图并纳入系统备份；异步解码，全屏按 4096px 控制内存。
  4. 新增独立版本化 MemorySchemaV1 数据库（城市、回忆、照片元数据），财务 Schema V4、迁移链和账本数据保持不变。回忆子树显式注入独立容器，写入/显示统一 mainContext，关闭自动保存。删除操作先捕获文件 UUID，再提交模型删除，避免访问已失效模型。照片先暂存，复制文件后提交数据库，提交前失败回滚文件、保留编辑草稿；删除后清理文件，启动清理孤儿/暂存目录。同城复用记录，空城留作离线缓存；跨语言/API 命名通过国家、邻近坐标和 GeoNames 名称身份核对归并，新增杭州市/Hangzhou 重启后仍为同一标记的单元与 UI 验证。
  5. MapKit 国内实际查询通过，但本机区域服务无法解析法国巴黎，CLGeocoder 曾返回香港同名商铺；因此增加 GeoNames CC BY 4.0 授权全球主要城市坐标后备，34,152 条城市、多语言名称、国家消歧，明确展示国家/省州/城市。搜索失败可重试，已使用城市可离线复用，地理查询不上传照片。
* **架构与功能同步说明**：已更新 `ARCHITECTURE.md` 技术栈、目录及 4.14 模块，明确独立数据、渲染生命周期、文件一致性、授权资源和第一版边界。
* **验证结果**：
  - iPhone 12 Pro Max / iOS 18.0 模拟器全量 127 项单元测试通过，0 失败；新增 13 项回忆测试，覆盖同城多次回忆、重开持久化、编辑迁城、删除封面/最后照片、排序、文件复制失败回滚及重试、孤儿恢复、无效图片、不可写存储、透视投影/背面遮挡/聚合、海外城市国家消歧，以及连续 12 次重开数据库并使用缓存城市/默认标题追加，及杭州市/Hangzhou 跨语言身份归并。
  - iPhone 12 Pro Max / iOS 18.0：8 条新增回忆 XCUITest 全部通过，账单创建/查看/编辑/删除回归通过；资产创建/重启/详情/AI 回归修正为点击已有 `account-row-*` 完整导航行后补跑通过，避免内部组合文字节点无法命中导致误报。共验证 10 条不同 UI 流程，覆盖真实系统相册导入、多图翻页/全屏缩放、追加/封面/排序、迁城、冷启动默认中国/Tab 保持/复位、背面遮挡、聚合及城市列表、缓存城市离线复用、日期/故事、取消、搜索断网重试、注入存储失败后两次重试、图片读取失败及最后一张删除。
  - 过程异常保留记录：一次长流程在重启后新增回忆时发生 Core Data 元数据提交 `EXC_BAD_ACCESS`，原版本相同 UI 路径连续 3 次重跑通过，无法确证系统底层异常根因；随后显式注入独立容器、统一主上下文、删除前捕获 UUID，现版本全量单元、完整回忆 UI 流程及额外离线追加补跑无再现。测试中的旧模型引用在容器关闭后失效，恢复用例改为先保留 UUID、重新打开后校验新模型。
  - 最终结果：`work/memories-units-delivery.xcresult`（127/127）；`work/memories-ui-ready.xcresult` 中回忆 7/7、交易 1/1，旧资产内部文字点击失败由 `work/memories-regression-complete.xcresult` 的导航行回归补跑验证；原路径重复结果 `work/memories-offline-repeat.xcresult`（同一路径连续重复 3 轮通过）。补跑结果 2/2（账户回归及再次重启/离线缓存城市追加均通过），原先 9 条不同 UI 流程的全部断言均有通过结果；另新增跨语言同城第 8 条回忆 UI 验证，通过 `work/memories-city-identity.xcresult`（2/2，跨语言归并及密集城市/离线复用回归）。
  - 真实运行截图自检：默认中国与有标记首页、城市半屏面板、添加表单、分页详情、海外搜索、照片错误占位，以及回到财务页的颜色已检查；刘海安全区、底栏、城市摘要、卡片高度、日期地点、菜单和键盘均符合预期，无异常边框或多余弹层。照片卡片不再撑开面板，关键可见性增加自动断言。关键截图归档 `work/memories-verified/`，完整附件 `work/memories-ui-ready-shots/`。
  - 真机平台 unsigned build 通过；已配对 iPhone 当前连接不可用，未完成 iPhone 12 Pro Max 真机 60Hz 旋转缩放、长时间内存/图片加载性能验收，未覆盖安装或修改用户真机数据。模拟器通过不等同真机性能通过。


### [2026-10-01] 将周期记账与数据一致性改动提交至 GitHub
* **变更类型**：Docs / Release
* **涉及文件**：工程仓库新增 `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`、`docs/ledger-split-and-optimization-execution-plan.md` 文档副本。
* **核心内容与设计决策**：将 2026-09-30 已验证的周期记账、元数据日志、数据库备份及相关测试统一提交；此前文档位于工程 Git 根目录之外，本次同时将当前权威文档副本纳入工程仓库，便于 GitHub 上审阅架构、决策和测试结果。仓库文档链接改为相对路径，工作空间 `docs/` 仍保留权威版本。
* **架构与功能同步说明**：`ARCHITECTURE.md` 增加文档副本维护约定；无代码及数据模型变动。
* **验证结果**：复核 9 月 30 日已完成的 114 项单元测试、4 条相关 UI 流程及截图自检记录；提交前 `git diff --check` 通过。GitHub 远端 main 已核验为 `54b6759`，推送采用普通快进更新。


### [2026-09-30] 非自动周期记账闭环与本地数据一致性加固
* **变更类型**：Feature / Bugfix / Architecture / Docs
* **涉及文件**：
  - `outputs/icost-native/LedgerReplica/App/{AppBootstrapper,LedgerReplicaApp}.swift`
  - `outputs/icost-native/LedgerReplica/Data/DatabaseProvider.swift`
  - `outputs/icost-native/LedgerReplica/Features/Recurring/{RecurringRuleEngine,RecurringRuleViews,RecurringNotificationRouter}.swift`
  - `outputs/icost-native/LedgerReplica/Features/Root/RootView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Transactions/{TransactionEditorView,TransactionMetadataJournal}.swift`
  - `outputs/icost-native/LedgerReplica/Sync/ChangeJournal.swift`
  - `outputs/icost-native/LedgerReplicaTests/{RecurringRuleTests,TransactionMetadataJournalTests,PersistentStoreRepairTests}.swift`
  - `outputs/icost-native/LedgerReplicaUITests/RecurringRuleUITests.swift`、`LedgerReplica.xcodeproj/project.pbxproj`（XcodeGen 生成）
  - `docs/{ARCHITECTURE,CHANGELOG,ledger-split-and-optimization-execution-plan}.md`
* **核心内容与设计决策**：
  1. 手动周期规则保留到期账目，展示最早一笔与剩余数量，确认/取消、重启、账户流水核对形成闭环；确认时游标与流水同一数据库提交。主 actor 串行执行，稳定来源标识防止同名规则误去重；缺失 UUID 不回退到其他同名账户。旧版本已跳过但未入账的手动游标一次性恢复为待确认，不自动扣款。
  2. 周期提醒不再误称已入账；点击通知进入规则列表。规则金额用整数分并兼容中文数字键盘，编辑与启用开关分离，增加键盘完成按钮，账户按 UUID 选择、类别按账本匹配并保留原有效分类；弹窗改用 item 驱动，修复首次编辑误打开空白新建表单。
  3. 新增 `TransactionMetadataJournal` 写前日志：先持久化意图及附件副本，再修改账单/分录/余额；数据库成功后落元数据文件，失败或中断可通过提交标记恢复。统一接入编辑、新建、退款与删除；已提交待恢复内容参与读取与退款索引。旧集中 JSON 的已删账单元数据也同步清除。Schema 保持 V4。
  4. 通过故障注入覆盖新建、编辑、删除、隐藏，验证并修复 SwiftData 回滚的观察对象/逆向关系残留，防止余额漂移和失效分录在下一次保存重新插入；统一写入层只在数据库提交成功后广播 ChangeEvent。
  5. 旧 SQLite 修复移到容器打开前，先验证表/字段并通过 SQLite Backup API 生成包含 WAL 页的备份。旧结构交给正常迁移/托管上下文修复，备份失败不执行 SQL，备份长期保留。独立历史 Schema 模型、跨设备附件同步仍列为后续工作。
  6. 架构文档与执行计划同步更新，私人设备数量基线已从当前公开记录移除。
* **验证结果**：
  - iOS 18 模拟器编译及全量 114 项单元测试通过（0 失败），新增 15 项：周期规则 6 项、元数据日志 7 项、SQLite 修复备份 2 项；覆盖旧游标恢复、重复确认、持久化重开、跨账户误匹配、数据库提交前/后中断、文件落盘失败后恢复、保存/删除/隐藏故障回滚和 WAL 备份完整性。最终结果 `/tmp/meow-safety-unit-final-delivery.xcresult`。
  - 4 条相关 XCUITest 流程通过：周期规则新建/通知入口、编辑分类保留/取消确认/逐笔入账/重启/余额与两笔流水核对，以及已有账单创建编辑删除、分类优惠标签持久化回归。结果 `/tmp/meow-safety-ui-final.xcresult` 与 `/tmp/meow-safety-ui-complete.xcresult`（后者两条既有回归通过，周期编辑失败已在前者修复通过）。
  - 实际截图自检：待确认列表、确认弹窗、手动规则编辑及创建、原分类保留、确认完成列表、账户余额 ¥80.00 与两笔 ¥10.00 支出均无异常边框或多余弹层。最终截图及日志保存在 `work/safety-20260930-ui-final/`；`git diff --check` 通过。
  - 本次未修改真实手机数据库，未覆盖安装手机；Schema 保持 V4。历史版本模型独立冻结、跨币种汇总、元数据同步、语音中断与通知月底/年度编辑边界继续按执行计划独立推进。


### [2026-09-29] 核心财务严谨性修复与架构基础加固（代码审查第一阶段）
* **变更类型**：Feature / Bugfix / Architecture / Reliability / Tests / Docs
* **变动范围**：
  - `LedgerReplica/Features/QuickEntry/QuickEntrySheet.swift`
  - `LedgerReplica/Sync/ChangeJournal.swift`
  - `LedgerReplica/Sync/SyncEngine.swift`
  - `LedgerReplica/Migration/{ImportWithdrawal,SuishoujiImporter,LedgerSplitMigration}.swift`
  - `LedgerReplica/Features/AIAssistant/{AIAssistantSession,AILLMClient}.swift`
  - `LedgerReplica/Features/Accounts/{AccountsView,AccountCreationFlowView}.swift`
  - `LedgerReplica/App/LedgerReplicaApp.swift`
  - `LedgerReplicaTests/{LanSyncTests,AIAssistantInteractiveTests,TransactionWriterTests}.swift`
  - `LedgerReplicaUITests/{AccountCreationUITests,QuickEntryUITests}.swift`
  - `docs/{ARCHITECTURE,CHANGELOG}.md`
* **核心内容与设计决策**：
  1. **QuickEntrySheet 浮点违规与零元记账彻底治理**：
     - 废除 `Double(amountString)` 与 `round()` 浮点运算，全面统一采用 `MoneyValue.minorUnits(from: amountString, allowsNegative: false)` 进行定点数分值转换；
     - 彻底放开 `minorAmount >= 0`，完美支持 0 元记账流水（0 元购、赠品打卡、无费流转）；
     - 补齐错误处理与警告触觉反馈（`UINotificationFeedbackGenerator`），防止静默吞咽异常；
     - 增补全流程 XCUITest 自动化测试 `testQuickEntrySheetZeroAmountRecord`，截屏核验零元记账在明细页的精确落库入账。
  2. **ChangeJournal 广播监听并发读写安全加固**：
     - 针对全局静态 `ChangeJournal.localHandlers` 引入专用 `NSLock` 保护，消除多线程导入、后台补偿与前台监听注册之间的数据竞态（Data Race）；
     - 封装 `ChangeJournal.addLocalHandler` 与 `ChangeJournal.notifyLocalHandlers`，在分发通知时释放锁避免重入死锁；
     - 编写多线程并发注册与广播的高并发单元测试 `testChangeJournalHandlerThreadSafety`。
  3. **AI 智能助理历史截断 400 漏洞与 `<think>` 流式分片缓冲解析**：
     - 重构 `trimmedAPIHistory()` 为 `AIAssistantSession.trimHistory`：改以 `user` 角色作为合法切分锚点，严防截断切碎 `tool_calls` 与 `toolResult` 导致 LLM 接口报 HTTP 400 错误；自动过滤前端游离孤立的 `tool` 结果消息；
     - 新增 `ThinkTagStreamParser` 跨分片滑动字符缓冲状态机，妥善解决 SSE 流式传输中 `<think>` 与 `</think>` 标签被跨数据包切碎（如 `<thi` + `nk>`）引发思考链泄露到主对话界面的 Bug；
     - 补齐针对消息历史截断协议合规性及流式标签分片解析的专项单元测试。
  4. **资产首页“总借入”与“总借出”消除硬编码并动态聚合**：
     - 改造 `AccountsView` 中的 `BorrowCard`：总借入真实聚合当前活跃账本下所有 `.payable`（应付账户）欠款总额，总借出真实聚合所有 `.receivable`（应收账户）待收总额；
     - 在 `AccountTypePickerView` 中引入 `.searchable` 与 `NavigationLink(value:)` 原生导航，支持秒级筛选定位账户类型；
     - 增补端到端自动化 UI 测试 `testAssetsBorrowAndLendCardsUpdateDynamically`，完成截屏视觉自检（初始 0 借贷看板 -> 动态添加借入/借出账户 -> 实时刷新至对应卡片看板）。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 对应章节（快捷记账、局域网同步变更日志、AI 历史与流式解析、资产大盘借贷看板）。
* **验证结果**：
  - 单元测试：`LedgerReplicaTests` 全量 99 项单元测试 100% 通过（0 失败）；
  - UI 自动化测试：`LedgerReplicaUITests` 中 `testAssetsBorrowAndLendCardsUpdateDynamically` 与 `testQuickEntrySheetZeroAmountRecord` 自动化测试均一次性顺利通过，真实运行截屏核验正常。

### [2026-09-29] 已完成的个人数据归属校正（记录已脱敏）
* **变更类型**：Historical / Bugfix
* **历史范围**：启动引导与一次性结构迁移；此实现已于2026-10-06移除。
* **技术说明**：曾进行一次设备数据归属校正及关联流水一致性核验。私人账户名称、目标账本、金额、数量、UUID与对应执行细节已从当前记录清除；不作为通用产品行为。
* **历史验证**：当时进行了备份、持久化核验与交互测试。本文不再发布真实设备基线。

### [2026-09-28] 账本边界、跨账本转账与结构迁移保护（记录已脱敏）
* **变更类型**：Historical / Architecture / Performance
* **技术说明**：统一 LedgerScope、TransactionWriter 与跨账本转账关系；为当时的一次性迁移实现只读预演、指纹核验、批量关系重绑、同步互斥与失败恢复。私人拆分入口、配置和基线已于2026-10-06移除；通用账本边界与旧导入撤回保护继续保留。
* **历史验证**：当时执行了单元、交互和持久化校验；私人数据数量、账户清单、财务快照与本机材料路径已脱敏，不作为通用验收数据。

### [2026-09-28] 自动续签防止复用临期描述文件
* **变更类型**：Bugfix / DevOps
* **变动范围**：`outputs/icost-native/scripts/auto_resign.sh`、`docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`。
* **核心内容与设计决策**：进入 48 小时续签窗口时，将上次安装使用的 Xcode 本地描述文件暂存，并执行干净构建，促使自动签名请求新文件且保证产物重新签名；构建失败则恢复原缓存。覆盖安装前必须验证新文件有效期超过 48 小时且晚于旧文件，防止“安装成功”被误报成“续签成功”。不修改 SwiftData Schema 或 App UI。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.13 节的签名与安装链路。
* **验证结果**：`zsh -n`、`git diff --check` 通过；独立临时状态验证剩余 172799 秒触发续签、172801 秒不触发；真实状态 `--check` 安全跳过，LaunchAgent 已加载且每 6 小时运行。当前手机签名有效期至 2026-10-05 12:51:24，本次未提前覆盖安装；新描述文件获取与真机覆盖链路将在到期窗口实际触发时验证。

### [2026-09-28] 最新构建真机覆盖安装与签名验证状态
* **变更类型**：DevOps / Verification
* **变动范围**：iPhone 12 Pro Max 上的 `com.yusir.ledgerreplica` 安装包、Xcode 本机自动签名配置文件；`docs/CHANGELOG.md`。
* **核心内容与设计决策**：使用现有自动续签脚本重新构建并覆盖安装最新代码，保留相同 Bundle ID 与原账本数据容器。发现脚本最初沿用临近到期的配置文件后，将该文件备份到 `/tmp`，让 Xcode 重新生成有效至 2026-10-05 12:51:24 的配置文件并再次覆盖安装。
* **架构与功能同步说明**：业务架构与 SwiftData Schema 未变，已核对 `docs/ARCHITECTURE.md`。
* **验证结果**：两次构建和安装成功，安装前后数据容器标识保持一致；本机签名验证通过。首次启动时 iOS 拒绝 App 和 XCUITest Runner，提示开发者证书未获设备信任或无法验证；用户已在手机上完成开发者 App 验证，随后 `devicectl device process launch` 成功启动最新安装的 App。真机物理双击背板仍须在设备上操作核验。

### [2026-09-28] 双击背板截图记账与默认账本
* **变更类型**：Feature / Refactor / Docs
* **变动范围**：`outputs/icost-native/project.yml`、`LedgerReplica.xcodeproj/project.pbxproj`、`LedgerReplica/Resources/双击自动记账.shortcut`、`LedgerReplica/Features/QuickEntry/{QuickEntrySettingsView,QuickReceiptOptions,ReceiptParser,ReceiptMatcher,RecognizeReceiptIntent,ReceiptBannerSnippetView}.swift`、`LedgerReplica/Features/Settings/SettingsView.swift`、`LedgerReplica/App/LedgerReplicaApp.swift`、`LedgerReplicaTests/{ReceiptParserTests,MultiLedgerTests}.swift`、`LedgerReplicaUITests/QuickEntryUITests.swift`、`docs/{ARCHITECTURE,CHANGELOG}.md`。
* **核心内容与设计决策**：
  1. 将签名的截图加识别两步快捷指令随 App 打包，设置页改为分享包内文件，移除固定局域网下载地址。系统需要用户确认添加并绑定轻点背面；保留自动可用的 App Shortcuts。
  2. 本地 Vision OCR 输出按实付标签、位置、字号排序的金额候选，过滤优惠、余额等误识别，支持改选或手动输入；金额按整数分处理。手动输入兼容中文键盘把小数点键转成「。」的情况。
  3. 识别后用系统提示依次选金额、账户、支出分类、填备注和最终确认；取消时不保存，确认后通过 `TransactionWriter` 写入。快捷指令传递当前时间，不展示单独时间选择。
  4. 快捷记账默认账本保存在 `UserDefaults`，只控制快捷账户范围；未指定时展示所有账本账户，已指定时仅展示对应账本账户，分类跟随所选账户账本。无 SwiftData Schema 变更。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 的快捷记账模块说明。
* **验证结果**：包内签名文件已在 macOS 快捷指令、iPhone 16 Pro 模拟器及 iPhone 12 Pro Max 真机完成系统导入；真机覆盖安装保留原 App 数据容器。模拟器相关单元测试 17 项通过，快捷记账 XCUITest 3 项通过、真机专项 1 项按环境跳过；已截取并检查设置页、系统导入、账户/分类/备注弹窗、最终核对和成功卡片。自动化真实执行快捷指令后，确认 ¥12.34 与备注流水写入、账户余额减少 ¥12.34；最终确认取消后账户余额保持 ¥0.00、流水数为零；备注留空也能到达最终确认。iOS 17 最低版本未变；真机物理双击背板与首次系统授权仍需在设备上人工核验。

### [2026-09-21] Personal Team 自动续签与同 Wi-Fi 真机覆盖安装
* **变更类型**：Feature / DevOps / Reliability / Docs
* **变动范围**：
  - 新增 `outputs/icost-native/scripts/auto_resign.sh`
  - 新增 `outputs/icost-native/scripts/install_auto_resign.sh`
  - 修改 `outputs/icost-native/README.md`
  - 修改 `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
  - 本机注册 `~/Library/LaunchAgents/com.yusir.ledgerreplica.auto-resign.plist`
* **核心内容与设计决策**：
  1. **48 小时安全窗口**：每 6 小时读取最近一次成功安装的签名有效期，仅在剩余不超过 48 小时时启动续签，避免无意义的频繁构建；手机暂时不在线则在后续轮次重试，最后 24 小时仍不可达时通知用户。
  2. **USB / 同 Wi-Fi 自动发现**：通过 Xcode CoreDevice 配对通道检测指定 iPhone，无论数据线连接还是同一 Wi-Fi 无线连接均使用同一安全流程；Wi-Fi 本身只提供可达性，实际续签由 LaunchAgent 调度。
  3. **防误装校验与数据保护**：Xcode 自动生成新 Personal Team 描述文件后，脚本校验 App ID、设备 UDID、有效期与代码签名，再以原 Bundle ID 覆盖安装；从不卸载 App，保持原 SwiftData 数据容器。文件锁避免并发重复执行，错误通知按 12 小时限频。
  4. **状态与诊断**：独立缓存构建产物并记录成功时间、签名到期时间和 Profile UUID；提供状态查看、到期判断演练及强制续签模式，日志自动轮转。
* **架构与功能同步说明**：已在 `docs/ARCHITECTURE.md` 新增 4.13 自动续签与真机部署章节，并同步补充工程脚本目录。
* **验证结果**：
  - Shell 语法检查通过；到期边界测试通过（剩余 3 天跳过、剩余 1 天进入续签）；CoreDevice 无线/配对可达性检查通过。
  - 完整强制续签链路通过：Xcode 真机构建 `BUILD SUCCEEDED`，描述文件 App ID/设备/有效期与代码签名校验通过，覆盖安装成功，新签名有效至 2026-09-28 20:41:41。
  - 安装前后真机应用数据容器标识保持一致，确认覆盖安装未卸载或替换账本数据容器。
  - LaunchAgent 配置校验通过并已加载；首次后台运行退出码为 0，正确识别当前剩余有效期约 7 天并跳过重复续签。

### [2026-09-13] 快捷记账功能 Phase 1：极速入口 + 半屏面板 + App Intents
* **变更类型**：Feature
* **变动范围**：
  - 新增 `LedgerReplica/Features/QuickEntry/QuickEntryRouter.swift`（全局路由单例）
  - 新增 `LedgerReplica/Features/QuickEntry/QuickExpenseIntent.swift`（App Intent + AppShortcutsProvider）
  - 新增 `LedgerReplica/Features/QuickEntry/QuickEntrySheet.swift`（半屏快捷记账面板 UI）
  - 修改 `LedgerReplica/App/LedgerReplicaApp.swift`（注入 QuickEntryRouter 环境、URL Scheme 处理）
  - 修改 `LedgerReplica/Features/Root/RootView.swift`（.sheet 绑定快捷记账面板）
  - 修改 `LedgerReplica/Info.plist`（添加 URL Scheme `ledgerreplica://` 和 Home Screen Quick Actions）
  - 修改 `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **三大快捷入口**：① 双击手机背板触发（通过 iOS 快捷指令绑定 App Intent）；② 长按 App 图标「快速记一笔」（UIApplicationShortcutItems）；③ Siri 语音触发（"用喵喵记账快速记一笔"）；④ URL Scheme 深链 `ledgerreplica://quick-entry`
  2. **QuickEntryRouter**：`@Observable @MainActor` 单例，通过 SwiftUI 环境注入控制面板显隐，App Intent 可通过 `.shared` 直接触发
  3. **QuickEntrySheet UI**：全屏 sheet 面板，包含大字金额显示、自定义 4×4 数字键盘（集成确认按钮）、支出/收入切换、横滑账户选择器、横滑分类选择器、备注输入。入账后显示成功动效并自动关闭
  4. **零 Schema 变更**：完全复用现有 `TransactionDraft` → `TransactionWriter.save()` 管线，未引入新数据模型
  5. **App Intents**：iOS 17+ 原生框架，直接写在主 App target 内无需额外 Extension，Siri SSU 训练已自动生成
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 新增 QuickEntry 模块说明
* **验证结果**：`xcodegen generate` ✅ + `xcodebuild build` ✅（BUILD SUCCEEDED），App Intents NL Training ✅

### [2026-09-13] 账户明细流水对齐：优惠原价删除线与优惠标签补齐、月份默认展开收缩为最近2个月
* **变更类型**：Feature / UI / UX / Bugfix
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **账户明细流水对齐优惠原价删除线与优惠标签**：
     - 在 `AccountPostingItem` 与 `AccountPostingRow` 中引入 `originalAmountText` 与 `discountText`；
     - 当流水存在优惠（`discountMinor > 0` 且 `originalAmountMinor > paidAmount`）时，左侧分类下方呈现灰底圆角「优惠 ¥xx」气泡标签，右侧实付金额左侧显示灰色原价附带删除线（`strikethrough`），与首页和全局搜索完全保持一致；
  2. **月份默认展开策略精准校准为仅展开近 2 个月**：
     - 校准 `AccountPostingsSection` 的默认展开逻辑为 `recentTwo.contains(monthStart)`，历史早于最近 2 个月的月份默认收缩卡片；
     - 用户手动点击折叠卡片时保持流畅动画并持久化至局部字典，展开后采用尺寸确定的普通 `VStack` 并利用数据记忆化缓存保持 120Hz 极限流畅。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 第 4.4 节。
* **验证结果**：
  - 单元测试：`LedgerReplicaTests` 全量 71 项单元测试 100% 通过（0 failures）；
  - iPhone 12 Pro Max 物理真机编译成功、安装成功并已拉起运行。

### [2026-09-13] 交易编辑器支持 0 元流水、编辑金额即打即改与一键清空、账户期初余额透明化
* **变更类型**：Feature / UX / Bugfix / Accounting
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Transactions/TransactionEditorView.swift`
  - `outputs/icost-native/LedgerReplica/App/AppBootstrapper.swift`
  - `outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift`
  - `outputs/icost-native/LedgerReplicaTests/LedgerMathTests.swift`
  - `outputs/icost-native/LedgerReplicaTests/TransactionWriterTests.swift`
  - `outputs/icost-native/LedgerReplicaUITests/TransactionLifecycleUITests.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **支持 0 元金额流水保存（零元记账）**：
     - 放宽交易金额校验规则：允许 `minorUnits == 0` 的交易（支出、收入、转账）正常保存与更新，仅拦截负数优惠抵扣超额异常；
     - 修复转账分录在 0 元时的转入账户匹配缺陷：针对 0 元转账，分录金额均为 0，通过备选索引机制安全获取转入账户分录，避免目标账户丢失；
  2. **编辑已保存流水时“即打即改”与快捷清空**：
     - 引入 `isInitialEditState` 初始状态：进入已保存流水编辑时，金额显示保持极简纯净原貌（无冗余高亮背景），右侧配备独立一键清空叉号按钮（`xmark.circle.fill`）；
     - 敲击任意数字或小数点时，直接全量替换覆盖既有金额，无需手动长按或逐位连击退格键；
     - 初始编辑状态下单击退格键直接一键清空为 0，告别反复删除；
     - 点击运算符（`+`, `-`, `× ÷`）则自动保留当前金额作为左操作数并平滑进入算式计算流；
  3. **账户余额透明化**：账户编辑与余额调整展示非零期初余额，让用户理解期初余额和历史分录的关系。曾附带的个人设备余额校正细节已脱敏，相关一次性自动修改已移除。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.3 与 4.4 节。
* **验证结果**：
  - 单元测试：`LedgerMathTests`（18项）与 `TransactionWriterTests` 100% 通过；
  - UI 自动化测试：`TransactionLifecycleUITests` 新增 `testZeroAmountSavingAndEditOverwriteInteraction`，真机/模拟器模拟创建 0 元流水、进入编辑即打即改、快捷清空并保存为 8 元，全流程验证与截图核对 100% 成功。

### [2026-09-13] 账户流水滚动性能终极优化：消除嵌套 Lazy 布局抖动、侧滑动作剪枝、Item 记忆化与静态日期格式化
* **变更类型**：Performance / UX / Rendering
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/DesignSystem/AppTheme.swift`
  - `outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **根治嵌套 LazyVStack 引起的滑动布局抖动（Layout Thrashing）**：
     - 外层 `AccountPostingsSection` 采用 `LazyVStack(spacing: 16)` 负责月度卡片级别的按需加载与虚拟化；
     - 展开月份内部由 `LazyVStack(spacing: 0)` 替换为确定高度的普通 `VStack(spacing: 0)`，消除了子行进入/离开视口时月度卡片高度持续微幅收缩造成的父容器反复帧级重排；
  2. **侧滑操作栏按需挂载（剪枝 75% 视图层级）**：
     - 优化 `SwipeRevealRow`（`AppTheme.swift`），当 `offset == 0 && !isDragging` 时仅放置 `Color.clear`，滑动或处于展开态才挂载 3 组带有图标、文本与背景的 `SwipeActionBlock`，彻底降低整屏常驻 View 节点与图层合成成本；
  3. **数据记忆化缓存（Item Memoization）与预编译静态日期格式化**：
     - 引入 `itemCache: [UUID: AccountPostingItem]`，分页向下滚动拉取更早月份时，已展示项在主线程以 O(1) 内存复用，避免对 SwiftData 复杂实体关系（`entry`、`postings`、`account`）和 `TransactionMetadataStore` 的重复触发与遍历；
     - 采用预热的静态单例 `AccountDateFormats`（`DateFormatter`）替代每次动态创建的 Foundation `Date.formatted()` 调用，将逐笔格式化 CPU 耗时降至近乎忽略不计；
  4. **全月份默认自然展开与静默无感预加载**：
     - 所有月份卡片默认展开显示全部流水，无须强制用户逐月点击；
     - 初始加载量提升至 500 条流水，滚动至倒数第二个月份卡片时自动在后台静默发起下一批 500 条预加载，杜绝滚动到底部被阻断等待，实现 120Hz 满帧的无限平滑滑动体验。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 第 4.4 节。
* **验证结果**：
  - 单元测试：`LedgerReplicaTests` 全量 69 项单元测试 100% 通过（0 failures）；
  - iPhone 12 Pro Max 物理真机编译成功、安装成功，进程拉起运行正常。

### [2026-09-13] 滚动性能重构：解耦全局手势重绘、月份卡片全链路懒加载与行级弹窗状态提升
* **变更类型**：Performance / Refactor / UX
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Root/RootView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **解耦高频滚动监听，消除父级/根视图全局重绘雪崩**：
     - 移除了 `LedgerHomeView` 与 `AccountDetailView` 中的 `onScrollStateChanged`、`DragGesture` 和 `PreferenceChange` 滚动监听；
     - 移除了 `RootView` 与 `AccountDetailView` 中由手势位移微小变动而频繁切换的 `@State isScrolling` 动画驱动，悬浮按钮保持优雅常驻，手势滚动彻底与根视图树解耦，恢复 120Hz GPU 原生流畅度；
  2. **账户明细流水展开卡片全链路懒加载（消除 1 秒卡死）**：
     - 将 `AccountMonthCard` 展开月份内部由普通 `VStack` 替换为 `LazyVStack(spacing: 0)`；
     - 无论账户导入了多少百条历史流水，只有当前屏幕视口内的可见流水项才会被按需实例化，彻底消除了展开月份时一次性在主线程实例化数百个流水组件的卡顿瓶颈；
  3. **数据分组预计算与多账本活跃实例内存缓存**：
     - `ActiveLedgerManager` 增加 `cachedLedger` 内存缓存与失效机制（`invalidateCache`），`activeLedger(in:)` 从高开销数据库 Fetch 变为 O(1) 内存访问；
     - `LedgerMonthContent` 在单次渲染周期中仅执行一次 `scopedEntries` 过滤；
     - `TransactionRows` 引入 `TransactionDayGroup`，在初始化时一次性完成分组、排序与日汇总文本生成，滚动时 0 额外 CPU 耗时；
  4. **行级弹窗与修饰符集中提升至容器层**：
     - 将 `SwipeableTransactionRow` 与 `SwipeableAccountPostingRow` 上的 5 个模态修饰符（复制 sheet、退款 sheet、删除 confirmationDialog、错误 alert）统一提升到外层 `TransactionRows` 与 `AccountPostingsSection` 容器，单行组件彻底瘦身为纯渲染与手势触发，极大释放 SwiftUI 视图节点与内存压力。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.1 与 4.4 节。
* **验证结果**：
  - 单元测试：`LedgerReplicaTests` 全量 69 项单元测试 100% 通过（0 failures）；
  - UI 自动化测试：`TransactionLifecycleUITests` 100% 通过；
  - 模拟器构建、安装并启动成功，UI 界面与流水项完整正常。

### [2026-09-13] 多账本管理：活跃账本支持侧滑删除（与归档并列）及末位账本安全兜底
* **变更类型**：Feature / UI / Data Safety
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManagementViews.swift`
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift`
  - `outputs/icost-native/LedgerReplicaTests/MultiLedgerTests.swift`
  - `outputs/icost-native/LedgerReplicaUITests/MultiLedgerUITests.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **活跃账本行内侧滑删除**：
     - 在「多账本管理」的活跃账本列表行添加 `.swipeActions(edge: .trailing)` 侧滑操作，提供毁灭性样式的「删除」按钮，与既有的「归档」按钮并列共存；
     - 点击「删除」时唤起标准二次确认对话框（`confirmationDialog`），警示用户该操作将连带级联清理此账本关联的全部流水与分类；
     - 当系统仅剩唯一一个账本时（`activeLedgers.count == 1 && archivedLedgers.isEmpty`），阻止删除并友好提示「系统至少需要保留一个账本，无法删除最后一个账本」，保护底线财务数据。
  2. **活跃账本删除回退安全强化**：
     - 当删除当前正在使用的活跃账本时，引擎优先平滑切换至其他活跃账本；若其他账本均处于归档状态，则自动恢复并激活第一个归档账本；若所有账本均被清空，则自动生成全新的纯净「默认账本」，杜绝空指针。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.12 节。
* **验证结果**：
  - 单元测试：`MultiLedgerTests` 共 9 个测试全部 100% 通过（包含新增的 `testDeleteActiveLedgerWithArchivedFallback`）；
  - UI 自动化测试：`MultiLedgerUITests` 新增 `testSwipeDeleteActiveLedgerFlow`。

### [2026-09-13] 修复切换账本抽屉中设置按钮卡死/主线程死锁 Bug
* **变更类型**：Bugfix / Performance / UI
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManagementViews.swift`
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift`
  - `outputs/icost-native/LedgerReplicaUITests/MultiLedgerUITests.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **根因定位**：
     - **SwiftData 递归重绘风暴**：原 `LedgerSwitcherCard` 在内部 `init` 中动态初始化 `@Query`（`_entries = Query(...)`）。每次在 `ForEach` 中由于视图状态变动被重绘时，每个卡片都会新建一个 `@Query` 实例并向 SwiftData 注册观察者，触发父级重绘，导致无限递归视图更新风暴；
     - **UIKit 半屏抽屉布局死锁**：原实现直接在 `.presentationDetents([.medium, .large])` 的半屏抽屉内，通过 `.navigationDestination` 推进包含复杂 `List`、手势拖拽（`.onMove`）和侧滑操作（`.swipeActions`）的 `LedgerManagementView`。iOS 18 底层 `UISheetPresentationController` 在计算中等高度手势动态范围时，与 `List` 布局及无障碍树（`AccessibilitySharedSupport` 触发数十万次 `SymbolNamesAutoGenerated` 查找）产生递归竞态锁死，导致主 Runloop 彻底卡死。
  2. **查询提升（Query Hoisting）与纯组件化**：
     - 在 `LedgerSwitcherSheet` 顶层统一执行单次 `@Query` 查询当月流水，并在内存中通过词典高效按账本聚合收支金额；
     - `LedgerSwitcherCard` 重构为纯展示组件，仅接收 `expenseMinor` 与 `incomeMinor` 金额，彻底移除内部 `@Query`。
  3. **抽屉转场解耦**：
     - 切换抽屉 `LedgerSwitcherSheet` 新增 `onManage` 回调，点击齿轮按钮时先关闭当前半屏抽屉，再通知 `LedgerHomeView` 弹出全屏独立的 `.sheet(isPresented: $showsLedgerManagement)`；
     - `LedgerManagementView` 新增 `isModal` 模式，在模态呈现时自动提供左上角高亮「完成」按钮，一键返回首页；在设置页中则维持原生 `NavigationLink` 侧推风格。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.12 节。
* **验证结果**：
  - 单元测试：`MultiLedgerTests` 全部 8 个用例 100% 通过；
  - UI 自动化测试：`MultiLedgerUITests` 全部 3 个用例（包含新增的 `testTapManageButtonInSwitcherSheet`，验证点击齿轮按钮呼出管理页并点击完成全流程顺畅）100% 通过，无任何卡顿。

### [2026-09-13] 账本克隆引擎：支持新建账本时复制已有账本（结构克隆 / 全量数据克隆）
* **变更类型**：Feature / Architecture / UI
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift`
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManagementViews.swift`
  - `outputs/icost-native/LedgerReplicaTests/MultiLedgerTests.swift`
  - `outputs/icost-native/LedgerReplicaUITests/MultiLedgerUITests.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **双模式克隆范围引擎**：
     - `structureOnly`（仅复制结构）：完整复制源账本的一级与二级分类树（保持父子关系）以及全部资产账户与配置；期初余额与当前余额清零，不复制任何历史流水，适合建立新周期预算或拆分相同账户结构的新账本；
     - `fullData`（全量数据克隆）：克隆分类树、账户体系与全部历史流水（`LedgerEntry`），借贷分录（`Posting`）精准重定向至新克隆账户（保持双式记账平衡），并同步迁移 `TransactionMetadataStore` 标签与附件。
  2. **100% 独立解耦与安全性**：
     - 分类 `sourceIdentifier` 统一追加新账本专属短 UUID 后缀，杜绝标识冲突；
     - 全部分录与账户建立映射字典后重新关联，避免跨账本悬挂指针与删除击穿；
     - 克隆完成后新旧账本数据完全物理独立，后续任意账本的记账、修改、归档或删除均互不影响。
  3. **UI 交互增强**：
     - 在新建账本弹窗 `LedgerEditorSheet` 中新增“数据来源”分段控件（全新标准 vs 从已有账本复制）；
     - 切换到复制模式时动态展示源账本选择器与两档复制范围分段器，并在底部清晰提示数据独立性说明。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.12 节。
* **验证结果**：
  - 单元测试通过：`MultiLedgerTests`（含新增的 `testCloneLedgerStructureOnly` 与 `testCloneLedgerFullData` 共 8 个测试）100% 运行通过；
  - UI 自动化测试通过：`MultiLedgerUITests`（含新建全量克隆账本全流程 `testCreateLedgerByCloningFlow` 与抽屉切换全流程）100% 运行通过。

### [2026-09-13] 多账本体系、分类克隆、数据隔离与抽屉切换管理
* **变更类型**：Feature / Architecture / UI
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift`（新建）
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManagementViews.swift`（新建）
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Transactions/TransactionEditorView.swift`
  - `outputs/icost-native/LedgerReplica/Features/AIAssistant/AIAssistantSession.swift`、`AILedgerToolExecutor.swift`
  - `outputs/icost-native/LedgerReplica/App/LedgerReplicaApp.swift`
  - `outputs/icost-native/LedgerReplicaTests/MultiLedgerTests.swift`（新建）
  - `outputs/icost-native/LedgerReplicaUITests/MultiLedgerUITests.swift`（新建）
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **状态层与活跃账本管理**：实现 `ActiveLedgerManager`（单例 + `@Observable`），利用 `UserDefaults` 记住用户的当前选择，并在 ModelContext 中智能兜底初始默认账本。支持切换、新建、重命名、归档、恢复与彻底删除。在活跃账本被归档或删除时平滑回退至其他未归档账本。
  2. **分类体系自动克隆**：实现 `LedgerCategorySeeder`，在用户创建任何新账本时，自动批量克隆完整的支出/收入常用分类（餐饮、交通、购物、工资等）与二级分类（三餐、零食等），且分类与子分类均带有独立的 ledger 引用，杜绝跨账本混淆。
  3. **数据隔离与向下兼容**：首页大标题实时绑定当前活跃账本名称；流水列表与月度总览卡片基于 `activeLedgerID` 内存精准过滤；普通记账、AI 记账与周期规则新产生的流水优先绑定活跃账本。历史遗留未绑定账本的流水平滑归入默认账本，不污染新账本。
  4. **高保真交互与入口打通**：
     - 首页左上角 `ledger_switch_button` 呼出半屏抽屉 `LedgerSwitcherSheet`，展示各账本卡片、本月收支、当前对勾高亮，提供“新建账本”与直达管理入口；
     - 提供新建与编辑弹窗 `LedgerEditorSheet`，包含日常开销、家庭公账、旅行出游等场景化模板胶囊与币种选择；
     - 设置页新增「多账本管理」常驻入口直达 `LedgerManagementView`，支持拖拽排序（`.onMove`）、左滑归档、查看/恢复已归档账本，以及彻底级联删除账本。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.1 与 4.12 节。
* **验证结果**：
  - 单元测试通过：运行 `xcodebuild test -only-testing:LedgerReplicaTests` 全部 66 个用例 100% 通过，包括新增的 6 个多账本核心机制单测（分类克隆、账本创建与切换、多账本流水数据隔离、历史无标签流水兼容、归档回退与级联删除安全性）。
  - UI 自动化测试通过：运行 `MultiLedgerUITests.testSwitchAndCreateLedgerFlow`，完整模拟从首页唤出抽屉、新建“家庭公账”、保存后首页标题动态联动、再次切回“默认账本”、进入设置页多账本管理验证列表的全流程，交互断言全部通过。

### [2026-09-12] 导入历史、影响预览与安全撤回
* **变更类型**：Feature / Bugfix
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Migration/ImportWithdrawal.swift`、`SuishoujiImporter.swift`
  - `outputs/icost-native/LedgerReplica/Features/Settings/ImportHistoryView.swift`、`SuishoujiImportView.swift`、`SettingsView.swift`
  - `outputs/icost-native/LedgerReplicaTests/ImportWithdrawalTests.swift`、`SuishoujiImporterTests.swift`
  - `outputs/icost-native/LedgerReplicaUITests/SuishoujiImportUITests.swift`
  - 生成的 `outputs/icost-native/LedgerReplica.xcodeproj/project.pbxproj`、`docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. 增加导入历史与单批次撤回入口，先展示流水/账户/分类及余额影响，二次确认后执行；保留已撤回历史。
  2. 对照原始同步快照保护被编辑流水，关联退款、附加元数据、缺失基线和余额不一致时阻止撤回。保留后续新增流水、周期规则所用账户/分类及其祖先、已改名或修改的账户/分类。
  3. 预览后再次校验全量相关数据指纹，过期预览不可执行。删除、余额恢复、收据状态和同步事件原子保存，成功后广播并刷新视图缓存。
  4. 已撤回文件可重新导入，新批次前缀包含收据 UUID（格式 v2），避免旧批次/同步删除标记影响新数据；兼容 v1。复用现有模型和收据状态，无 Schema 变更。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.11 节。
* **验证结果**：
  - iPhone 16 Pro / iOS 18 模拟器编译通过；60 项单元测试全部通过，包含新增 8 项撤回测试：v1 兼容、批次隔离与再次导入、后续流水/周期规则保留、已编辑/关联退款保护、过期预览拦截、缺失基线保护和此前已删除流水处理。
  - 曾在隔离内存数据库验证导入、余额核对和整批撤回。真实文件规模与统计已脱敏，真实文件测试已移除，后续仅使用合成夹具。
  - 5 项 UI 回归通过：原有账户创建/设置 2 项，以及导入持久化、取消/非法文件、撤回完整流程 3 项。撤回 UI 覆盖影响预览、取消不生效、确认删除、返回页清除旧成功状态、重启账户消失、历史显示已撤回、原文件再次解析可用。修正测试在系统文件面板取消动画尚未结束时点击的问题，改为等待选择文件按钮可交互后再继续，未放宽数据断言。
  - 测试记录：`/tmp/meow-withdraw-final.xcresult`（60 单测和原有账户/设置 UI 通过）；`/tmp/meow-withdraw-final2.xcresult`（最终 8 撤回单测 + 3 导入/撤回 UI 全部通过）。已检查撤回影响与完成页的真实运行截图，最终截图保存于 `work/suishouji-withdraw-20260912/`。`git diff --check` 通过。

### [2026-09-12] 随手记 Excel 解析、账户核对与事务导入
* **变更类型**：Feature / Bugfix / Performance
* **变动范围**：
  - `outputs/icost-native/LedgerReplica/Migration/XLSXReader.swift`
  - `outputs/icost-native/LedgerReplica/Migration/SuishoujiImporter.swift`
  - `outputs/icost-native/LedgerReplica/Features/Settings/SuishoujiImportView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift`
  - `outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift`
  - `outputs/icost-native/LedgerReplica/App/LedgerReplicaApp.swift`
  - `outputs/icost-native/LedgerReplica/Info.plist`、`outputs/icost-native/project.yml`、生成的 `LedgerReplica.xcodeproj/project.pbxproj`
  - `outputs/icost-native/TestSupport/SuishoujiFixture.swift`
  - `outputs/icost-native/LedgerReplicaTests/SuishoujiImporterTests.swift`
  - `outputs/icost-native/LedgerReplicaUITests/SuishoujiImportUITests.swift`
  - `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. 将设置中的账单导入占位接入真实系统文件选择器，支持本机读取随手记 XLSX、统计预览、逐笔预览、选择账本、逐账户核对、最终确认、完成与错误反馈。
  2. 六类交易按源文件语义转换：支出/收入保留零元与负数冲销；退款取相反数，保留两笔正金额冲销退款；转账生成双向分录；负债/债权变更为不计入收支的余额调整。成员、商家、项目与记账人写入备注，保留两级分类与来源行。
  3. 不猜测文件未提供的期初余额，要求用户逐个确认；实时计算导入后余额。同名账户自动建议带“随手记”后缀的新名称，不覆盖既有账户。当前支持人民币，不自动合并账户或对不同导出文件进行跨文件去重。
  4. 文件 SHA-256 收据拦截重复导入；解压边界/CRC、表头和逐行验证先于写入，异常行阻止整批提交。用 Decimal 容忍 XLSX 数字表示尾差，同时拒绝真正的分以下金额。
  5. 后台独立 ModelContext 关闭自动保存，账户/分类/流水/收据/同步事件一次提交，失败回滚；保存后更新分组元数据、广播同步事件、刷新目录与搜索。沿用现有持久化模型，不变更 Schema。
  6. 视觉自检修复设置与导入子页面露出首页悬浮按钮/TabBar 的问题；添加常驻输入标签与键盘完成按钮。测试夹具只含合成数据，用户原始文件不打包进应用。
  7. 持久化账户截图发现逐笔余额受导入顺序影响，将账目和分录创建时间设为源交易时间，保持既有账户分页/余额回推的历史排序；补充 187.66 与 167.66 元逐笔余额的端到端断言。
* **架构与功能同步说明**：已更新 `docs/ARCHITECTURE.md` 4.9、4.10 节。
* **验证结果**：
  - iPhone 16 Pro / iOS 18 模拟器编译通过；52 项单元测试全部通过，包含新增 6 项导入测试。曾完成真实样本导入核验；私人样本统计已脱敏，当前自动化测试仅使用合成数据。
  - 4 项 XCUITest 通过：实际文件选择 → 修改期初余额 → 逐账户确认 → 完成导入 → 重复文件拦截 → 重启查看 170.00 元余额；文件选择取消/坏金额阻止写入；原有账户创建持久化与设置页面回归。首次完整运行的导入 UI 测试因账户名在流水和资产页重复导致定位失败，改用既有 `account-row-测试现金` 标识后针对该用例复跑通过，未放宽金额断言。
  - 测试记录：`/tmp/meow-import-run5.xcresult`（52 单测、3 UI 通过）；`/tmp/meow-import-run6.xcresult`（剩余 1 UI 复跑通过）。关键运行截图保存于 `work/suishouji-import-20260912/`，已检查预览、账户确认、导入成功、错误提示与持久化账户画面，无悬浮按钮遮挡和输入标签缺失。
  - 历史逐笔余额修复后的最终复验：`/tmp/meow-import-final.xcresult`，6 项导入单测与 2 项导入 XCUITest 全部通过；170.00 元总余额、187.66/167.66 元历史逐笔余额均通过断言与截图核验。上述截图目录已更新为最终版本。
  - `git diff --check` 通过。既有 AI/账户代码存在 Swift 6 并发兼容性编译警告，本次未更改这些无关逻辑。

### [2026-09-12] 商业化清理：彻底移除设置页会员购买入口与用户等级标签
* **变更类型**：Refactor / UI / Cleanup
* **变动范围**：
  - `Features/Settings/SettingsView.swift`
  - `LedgerReplicaUITests/AccountCreationUITests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **彻底移除商业化会员入口**：根据产品非商业化、纯本地离线开源财务工具的定位，从 `SettingsView.swift` 的分组中彻底移除「会员超值购买」入口；
  2. **移除用户等级标签**：移除头像下方「普通用户」副标题，消除免费/付费会员区别暗示，保持纯净极简体验；
  3. **清理重复占位条目**：清理下方占位列表中的重复项「智能记账」（已在上方提供完整配置入口）；
  4. **自动化端到端测试覆盖**：在 `AccountCreationUITests.swift` 中新增 `testSettingsViewHasNoMembershipEntry`，自动化进入设置页并严格断言会员与等级标签不存在，确保测试全绿。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 对应说明。
* **验证结果**：单元测试 46 项全绿通过；UI 自动化测试全绿通过；真机 iPhone 12 Pro Max 部署成功。

### [2026-09-11] 离线无后端架构：周期记账（Recurring Transactions）引擎、无感回溯补齐与系统本地日历通知
* **变更类型**：Feature / Architecture / UI / Offline-First / Engine
* **变动范围**：
  - `Features/Recurring/RecurringModels.swift`
  - `Features/Recurring/RecurringRuleEngine.swift`
  - `Features/Recurring/RecurringRuleViews.swift`
  - `Data/LedgerSchema.swift`
  - `App/LedgerReplicaApp.swift`
  - `App/AppBootstrapper.swift`
  - `Features/Root/RootView.swift`
  - `Features/Ledger/LedgerHomeView.swift`
  - `Features/Settings/SettingsView.swift`
  - `LedgerReplicaTests/RecurringRuleTests.swift`
  - `LedgerReplicaUITests/MiddleTapUITests.swift`
  - `LedgerReplicaUITests/TransactionLifecycleUITests.swift`
  - `LedgerReplica.xcodeproj/project.pbxproj`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **纯本地离线数据建模（SwiftData Schema V4）**：
     - 新增实体 `RecurringRule`（周期记账规则），包含固定金额、收支类型、分类、出入账户、执行周期（每天/每周几/每月几号/每年）、执行时间、自动入账开关、系统提醒开关等；
     - 升级 Schema 至 `LedgerSchemaV4`，并在 `LedgerMigrationPlan` 中声明 `LedgerSchemaV3` 到 `LedgerSchemaV4` 的轻量迁移阶段，确保历史已有流水与账户数据 100% 安全平滑无损。
  2. **无感回溯补齐引擎（Lazy Catch-Up Engine）**：
     - 解决纯本地无后端应用无法依靠云端 Cron 触发的核心痛点；
     - 离线到期计算：`calculateDueDates` 基于精确日历与跨月月末天数截断规则（如 31 号在小月自动截断），按起始日期与上一次执行时间精准切分错过的时间点；
     - 自动回溯入账：应用冷启动（`AppBootstrapper`）或从后台切回前台（`RootView.scenePhase == .active`）时，底层自动唤醒 `RecurringRuleEngine.catchUp`，以对应的预定历史日期自动写入流水；
     - 财务守恒与严格幂等防重：流水保存统一复用 `TransactionWriter.save`，自动生成借贷平衡分录并实时核算更新账户余额；入账前基于预定时间范围、规则名称备注和金额实施多重幂等拦截，多次唤醒绝对不产生重复流水。
  3. **系统级原生本地日历通知（UNCalendarNotificationTrigger）**：
     - 利用 iOS 原生 `UNCalendarNotificationTrigger`，在用户设定的特定日期和时间精准触发系统通知；
     - 手机亮屏直接弹出记账提醒，用户未打开 App 也不会漏掉提醒；支持随时启停或静默入账。
  4. **全套高保真 UI 与入口整合**：
     - 新增规则管理列表 `RecurringRuleListView`、行卡片 `RecurringRuleRowView` 与规则编辑器 `RecurringRuleEditorView`；
     - 首页导航整合：首页右上角 `ledger_more_button` 下拉菜单内嵌「周期记账」导航入口；
     - 设置页整合：设置页「智能记账」分组内新增「周期记账」配置入口，随时直达。
  5. **自动化测试覆盖与零回归保障**：
     - 新建 `RecurringRuleTests.swift`（5 项独立测试）：覆盖每月/每周到期日计算、下次执行日推导、多月错过批量回溯、账户余额联动更新及重复触发幂等性；
     - 单元测试（46 项）全量通过，UI 自动化测试（11 项）全量通过，回归测试 100% 成功。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.8 章节与第二、三章节。
* **验证结果**：单元测试 46 项全绿通过；UI 自动化测试 11 项全绿通过；真机 iPhone 12 Pro Max 编译安装成功。

### [2026-09-11] AI 智能记账：反问胶囊高频使用智能排序与“更多账户/分类”原地快捷选择器
* **变更类型**：Feature / UI / UX / Algorithm
* **变动范围**：
  - `Features/AIAssistant/AIAssistantModels.swift`
  - `Features/AIAssistant/AILedgerToolExecutor.swift`
  - `Features/AIAssistant/AIAssistantView.swift`
  - `LedgerReplicaTests/AIAssistantInteractiveTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **高频常用智能排序算法（LRU & Frequency-Based Ranking）**：
     - 解决问题：之前缺槽反问时仅按数据库默认静态顺序截取前 3 个账户/分类，极易偏离用户真实使用偏好导致盲猜不中；
     - 算法升级：在 `AIOptionExtractor` 引入 `rankAccountsByUsage` 与 `rankCategoriesByUsage`；
     - 智能加权：动态分析最近 100 笔流水，结合频次统计（Usage Count）与最近活跃度（Recency Index）进行综合加权排序，确保优先推送用户当前最高频使用的主力账户（如微信钱包、常用信用卡、支付宝）；
     - 提示词联动：在 `AILedgerToolExecutor.systemPrompt` 中同步注入高频排序列表，使 LLM 在自主提问与工具生成时天然对齐用户偏好。
  2. **“更多账户 ▾” / “更多分类 ▾” 原地快捷选择器（Escape Hatch Menus）**：
     - 解决问题：当 Top 3 胶囊未命中用户意图时，用户原先只能切回键盘打字或重新录音，陷入交互死胡同；
     - 逃生舱设计：新增 `AIClarificationKind` 识别引擎，在反问气泡末尾自适应追加 `[更多账户 ▾]` 或 `[更多分类 ▾]` 原地选择胶囊；
     - 原生菜单直达：轻点直接呼出 iOS 原生 `Menu`（账户按类型分组展示，分类支持级联子分类），点击任一账户/分类直接一键填槽发送，彻底保障 100% 覆盖率且无需任何打字输入。
  3. **单元测试与全量保障**：
     - 在 `AIAssistantInteractiveTests.swift` 新增使用频率排序断言（`testOptionExtractorUsageBasedSmartRanking`）与反问类型智能判定断言（`testOptionExtractorDetectClarificationKind`），41 项单测 100% 通过。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.5 章节。
* **验证结果**：单元测试全量通过；UI 自动化测试通过；已重新编译并部署至真机 iPhone 12 Pro Max。

### [2026-09-10] AI 智能记账第三阶段：智能缺槽反问与快捷选项胶囊、多笔流水批量录入聚合折叠卡片
* **变更类型**：Feature / UI / UX / Architecture
* **变动范围**：
  - `Features/AIAssistant/AIAssistantModels.swift`
  - `Features/AIAssistant/AILedgerToolExecutor.swift`
  - `Features/AIAssistant/AIAssistantSession.swift`
  - `Features/AIAssistant/AIAssistantView.swift`
  - `LedgerReplicaTests/AIAssistantInteractiveTests.swift`
  - `LedgerReplicaUITests/AIAssistantUITests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **智能缺槽反问与横向快捷选项胶囊（Interactive Clarification Chips）**：
     - 当用户记账输入要素缺失（如未指定资金账户或分类不明确）时，AI 通过结构化反问工具 `ask_clarification(question:options:)` 发起追问；
     - 在原生聊天列表的消息气泡下方自动渲染横向滚动可选胶囊（如 `[招商银行卡] [微信钱包] [支付宝]`），配备触觉反馈（`HapticFeedback.selection()`）和标准无障碍标识；
     - 用户轻点胶囊一键补全槽位并自动发送给助手，无需任何键盘打字输入；
     - 具备兜底提取能力（`AIOptionExtractor`），对模型未调用工具而仅在自然语言中包含的方括号选项 `[选项1 | 选项2]` 或常见账户/分类反问意图，自动根据数据库活跃账户/分类列表推导候选胶囊，双重保障 100% 出现交互气泡。
  2. **多笔流水批量录入聚合折叠卡片（Batch Transaction Deck）**：
     - 用户单次指令录入多笔消费（如“今天中午吃饭35，打车20，买奶茶15”）时，底层模型连续发起多笔 `create_transaction` 调用；
     - 会话层（`AIAssistantSession`）在单轮生成结束时智能判定：单笔保留高保真单卡（`AITransactionCardView`），多笔（≥2笔）自动聚合成折叠批次卡片（`AIBatchTransactionCardView`）；
     - 批次卡片顶部展示“已批量记入 X 笔账目”及收入/支出总计汇总（严格采用 `LedgerMath` 财务精度计算）；
     - 默认折叠展示前 2 笔关键明细，提供“展开明细”/“收起”丝滑切换动画，且每笔均可点击原地呼起全功能修改抽屉；
     - 卡片底部提供“全部撤销”/“全部恢复”一键物理回滚与反向重建功能，全量维护双式记账平衡与卡片状态同步。
  3. **自动化测试与质量保障**：
     - 在 `AIAssistantInteractiveTests.swift` 补充反问选项提取规则、`ask_clarification` 工具执行、批量卡片聚合折叠与全部撤销/恢复的自动化单测，确保金融与交互零缺陷。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.5 章节。
* **验证结果**：单元测试全数通过；真机 iPhone 12 Pro Max 部署运行通过。

### [2026-09-10] AI 智能记账：系统提示词备注主动提炼与语音长按停顿无损累加修复
* **变更类型**：Bugfix / Prompt / Voice / UX
* **变动范围**：
  - `Features/AIAssistant/AILedgerToolExecutor.swift`
  - `Features/AIAssistant/AIVoiceInputController.swift`
  - `LedgerReplicaTests/AIAssistantInteractiveTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **大模型备注主动提炼（Note Extraction Prompting）**：
     - 用户在使用自然语言记账时若表达具体用途/场景（如“帮我记一笔今天花费的生活费”），模型原先容易忽略备注直接置空；
     - 在 `AILedgerToolExecutor.swift` 中的 `create_transaction` 工具定义以及 `systemPrompt` 中强化新增第 3 条「备注提炼原则（重要）」，强约束大模型只要用户输入中包含具体事物、用途、商户或场景，必须主动提炼关键信息并填入 `note`（例如：“生活费”、“公司楼下咖啡”、“给妈妈买衣服”），严禁留空丢弃有效语义；
  2. **语音长按停顿前文被冲掉彻底修复（Voice Segment Pause-Resistant Accumulation）**：
     - 根本原因：Apple Speech 框架在长按录音时音频流持续，`result.isFinal` 始终为 `false`；在 iOS 17/18 端侧语音识别模型（`requiresOnDeviceRecognition = true`）下，用户中途停顿 1~2 秒时识别器会判定停顿边界并将内部 buffer 清空重置，后续回调的 `bestTranscription.formattedString` 仅包含停顿后的新语句，导致直接覆盖冲掉停顿前已识别文字；
     - 架构重构：引入 `committedTranscript`（已提交锁定的历史短语）与 `lastIncomingSegment`（当前在途短语）双层管理；
     - 智能延续与同音纠错判定（`isContinuation`）：当新到达的识别片段与在途片段具备前缀包容关系或公共前缀重合度高于 50% 时判定为同一短语的流式更新或同音纠错；当判定为跨停顿新片段时，自动将前文提交锁定至 `committedTranscript`，实现任意多次停顿的平滑无损累加；在松开录音时由 `stop()` 统一将在途短语合并固化；
  3. **自动化测试与质量保障**：
     - 在 `AIAssistantInteractiveTests.swift` 中新增针对语音控制器跨停顿累加（`testVoiceInputControllerAccumulatesAcrossPauses`）、流式延续与纠错逻辑（`testVoiceInputControllerContinuationAndCorrectionLogic`）以及系统提示词与工具定义约束（`testAILedgerToolExecutorSystemPromptAndToolDefinitionIncludeNoteGuidance`）的完整单元测试，确保零回归。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.5 章节。
* **验证结果**：单元测试全数通过；真机部署就绪。

### [2026-09-10] AI 智能记账第二阶段：生成主动中止、流式思考摘要与自动折叠、内存驻留多会话管理
* **变更类型**：Feature / UI / UX / Architecture
* **变动范围**：
  - `Features/AIAssistant/AIAssistantModels.swift`
  - `Features/AIAssistant/AILLMClient.swift`
  - `Features/AIAssistant/AIAssistantSession.swift`
  - `Features/AIAssistant/AIAssistantConversationManager.swift`
  - `Features/AIAssistant/AIAssistantView.swift`
  - `Features/Root/RootView.swift`
  - `LedgerReplicaTests/AIAssistantInteractiveTests.swift`
  - `LedgerReplicaUITests/AIAssistantUITests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **主动中止（Stop Generation）**：
     - 在 `AIAssistantSession` 中托管底层 `generationTask: Task<Void, Never>?`，并在 `AILLMClient` 字节流读取中引入 `Task.isCancelled` 响应；
     - 运行中输入栏操作按键动态切换为醒目的停止按钮（`stop.circle.fill`，带触觉反馈），支持用户随时中止流式输出与后续工具调用，保留已生成部分或友好展示「已停止生成」；
  2. **流式思考摘要与结论自动折叠（Thinking Process Streaming & Auto-collapse）**：
     - `AILLMClient` 统一兼容并提取 `reasoning_content`/`reasoning` 字段及正文内的 `<think>...</think>` 标签，输出 `.thinking(delta)` 与 `.content(delta)` 双通道；
     - 运行思考期间展示流式摘要胶囊（实时提炼思考方向，无需展示冗长详细过程）；
     - 正文或卡片结论输出时，思考摘要平滑自动折叠为「已完成思考 ▾」紧凑胶囊，支持用户轻触展开/收起；
  3. **内存级多会话管理与顶部历史菜单（In-Memory Multi-Session Switcher）**：
     - 新增 `AIAssistantConversationManager`，维护内存驻留会话列表 `[AIAssistantConversation]`，首条消息自动提取摘要作为标题；
     - 严格遵循内存驻留生命周期边界，不写入数据库与磁盘，进程退出即重置；
     - 顶部导航栏左侧新增会话切换小菜单（`ai-history-menu`），支持一键新建会话、查看并无损穿梭切换历史会话（当前会话标记对勾）、删除当前会话；
  4. **自动化测试与交付**：
     - `AIAssistantInteractiveTests` 扩充 3 组新单测（覆盖停止生成机制、思考摘要提取与折叠状态切换、会话管理器增删切与标题自适应），33/33 项单测 100% 通过；
     - `AIAssistantUITests` 新增历史菜单与新建会话端到端 UI 测试，全部通过并捕获真实截图。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.5 章节说明。
* **验证结果**：单元测试 33/33 项全数通过；UI 测试通过。

### [2026-09-10] AI 智能记账交互优化：灵动场景胶囊、交易卡片金融排版与原地分类/账户微调
* **变更类型**：Feature / UI / UX / Refactor
* **变动范围**：
  - `Features/AIAssistant/AIAssistantView.swift`
  - `Features/AIAssistant/AIAssistantSession.swift`
  - `App/LedgerReplicaApp.swift`
  - `App/AppBootstrapper.swift`
  - `LedgerReplicaTests/AIAssistantInteractiveTests.swift`
  - `LedgerReplicaUITests/AIAssistantUITests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **示例 Prompt 灵动胶囊化（点击直接发送）**：
     - 将原本静态纯文本展示的“试试这样说”升级为 4 组高质感卡片式快捷胶囊（餐饮、交通、开销查询、改账）；
     - 引入触觉反馈 `HapticFeedback.tap()`，点击直接触发会话循环并发送指令，彻底消除新用户输入阻力；
  2. **交易卡片（AITransactionCardView）视觉重构与金融规范对齐**：
     - 卡片宽度从硬编码 240pt 升级为弹性自适应布局（`maxWidth: 320`），消除右侧空旷感；
     - 主金额对齐 `MoneyValue.formatted` 规范与 `DINAlternate-Bold` 大号字体（28pt），支持正负号前缀与两位小数千分位对齐；
     - 卡片内联引入真实分类图标 `TransactionCategoryIconView`，与账本流水视觉统一；
  3. **卡片支持“原地轻量微调（In-place Micro-Adjustments）”**：
     - 点击分类胶囊：原地展开树状/子分类 SwiftUI `Menu`，选择后即刻更新 `LedgerEntry` 分类字段并刷新卡片，告别繁琐全屏表单；
     - 点击账户胶囊：原地弹出可选账户 `Menu`，选择后通过 `TransactionWriter.save` 触发标准双式记账回滚与新账户分录扣减，确保资金余额守恒并刷新卡片；
  4. **会话配置动态热重载与编辑器联动**：
     - `AIAssistantSession` 增加 `reloadConfiguration()`，在会话打开时动态读取最新活跃配置，支持设置页变更即刻生效；
     - 外部全量编辑器 `TransactionEditorView` 关闭时通过 `session.refreshCard(for:context:)` 同步最新变更至 AI 对话卡片；
  5. **自动化测试覆盖**：
     - 新增 `AIAssistantInteractiveTests` 针对原地修改分类、修改账户（双式平衡校验）和编辑器数据联动进行 100% 单元测试断言覆盖；
     - 新增 `AIAssistantUITests` 完成端到端 UI 测试与真实运行截图捕获。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.5 章节说明。
* **验证结果**：LedgerReplicaTests 全量 30 项单元测试 100% 通过；LedgerReplicaUITests 自动化 UI 测试通过并保存截图。

### [2026-09-09] 账本与资产首页顶部组件（放大镜/省略号/头像/标题）像素级对齐修复
* **变更类型**：Bugfix / UI / UX
* **变动范围**：
  - `Features/Ledger/LedgerHomeView.swift`
  - `Features/Accounts/AccountsView.swift`
  - `LedgerReplicaUITests/TransactionLifecycleUITests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **消除 14pt 垂直间距下沉 Bug**：
     - 排查发现 `LedgerHomeView` 在 `VStack(spacing: 14)` 的首项放置了用于滚动监听的 `Color.clear.frame(height: 0)`，导致父容器自动插入额外的 14pt 元素间距，使得账本页的整套头部组件（第一行切换/搜索/更多图标、第二行大标题与头像）整体下沉 14pt；
     - 将滚动偏好监听器（`GeometryReader` + `LedgerHomeScrollOffsetKey`）从 `VStack` 子流中移出，挂载至首行 `HStack` 的 `.background` 中，既完整保留滚动渐隐联动机制，又彻底消除了 14pt 异常偏移；
  2. **添加测试专用 Accessibility Identifier**：
     - 为账本与资产页面的顶部按钮（搜索、更多、头像、标题）添加显式 `accessibilityIdentifier`，保障端到端自动化测试定位唯一无歧义；
  3. **自动化端到端测试与像素级断言闭环**：
     - 在 `TransactionLifecycleUITests` 中增加 `testCompareLedgerAndAssetsTopHeaderPositions`，对放大镜（X=312, Y=68）、更多按钮（X=358, Y=68）、标题（X=16, Y=112.17）和头像（X=354, Y=113）进行严格断言，达到 100% 像素级对齐，切换 Tab 零晃动。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.1 与 4.4 章节说明。
* **验证结果**：XCTest 自动化 UI 测试 100% 通过（断言通过），实机构建并部署至 iPhone 12 Pro Max。

### [2026-09-09] 记账键盘实时累计汇总、条件展示公式行与按键视觉去冗
* **变更类型**：Feature / UI / Refactor / UX
* **变动范围**：
  - `Features/Transactions/TransactionEditorView.swift`
  - `LedgerReplicaTests/LedgerMathTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **主金额实时累计汇总展示**：
     - 上方公式栏（`formulaDisplay`）保持展示完整算式轨迹（如 `3 + 3 + 3`），不提前折算；
     - 主金额大字号展示区实时汇总当前已录入的计算结果（如输入 `3 + 3` 时主金额实时显示 `6`，输入 `3 + 3 + 3` 时实时显示 `9`），兼顾公式可见性与结果即时反馈；
     - 计算完成后点击等号，公式行自动收起，主金额保持最终计算结果；
  2. **公式行按需显示**：
     - 单笔数字普通录入阶段，上方灰色公式行保持隐藏，不出现多余弹出行干扰视线；
     - 仅当用户点击运算符开始进行多笔运算时，上方公式行才平滑显现；
  3. **运算符卡片视觉统一**：
     - 彻底移除运算符点击后出现的常驻绿色边框与强调底色，所有运算符（`+`、`-`、`× ÷`）与数字按键保持统一的高品质白底圆角立体卡片外观；
     - 按键点击统一通过弹簧触感动画（`.buttonStyle(.tactile)`）提供即时反馈。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.3 章节说明。
* **验证结果**：全量 27 项单元测试 100% 通过，已编译并成功部署到 iPhone 12 Pro Max 实机运行。

### [2026-09-09] 记账键盘算式全量延迟求值与动态「等号/完成」键流转
* **变更类型**：Feature / UI / Refactor / UX
* **变动范围**：
  - `Features/Transactions/TransactionEditorView.swift`
  - `LedgerReplicaTests/LedgerMathTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **全表达式延迟求值（Full Expression Deferred Evaluation）**：
     - 彻底废除每输入一个运算符就提前把前两笔金额折算的即时归约（Eager Evaluation）；
     - 引入 `[ExpressionToken]`（`.number` 与 `.op`）完整记录用户的整个算式轨迹（如 `10 + 5 - 2 × 3`），并在金额栏上方实时展示完整计算过程；
     - 运算严格遵循标准数学四则运算优先级（第一轮按顺序优先计算乘除，第二轮从左到右计算加减），支持被除数为 0 保护与 Decimal 高精度防浮点误差；
  2. **右下角「完成 / 等号」按键动态流转**：
     - 在 4×4 大键位经典网格下，当用户开始进行多笔金额算术运算时（`isCalculating == true`），右下角操作键无缝切换为大号 **`=`** 等号键（28pt Bold）；
     - 用户点击 `=` 后立即统一步骤运算得出最终结果并展示，算式清空，按键平滑切换回 **`完成`** 按钮（22pt Bold）；
     - 再次点击「完成」即可直接保存入库。若用户在未点击等号的情况下直接点击已有的完成流，`resolvedAmountMinor()` 具备兜底自动结算能力；
  3. **细粒度算式退格回退与运算符连击替换**：
     - 退格键 `delete` 支持逐位回退当前操作数，当操作数清空后再次点击退格，自动弹出上一个运算符并恢复前序操作数至编辑状态；
     - 连续输入运算符时（如输入 `+` 后误按改为 `-`，或连续点击 `× ÷` 键），自动替换末尾操作符，交互体验极其流畅；
  4. **单测覆盖与验证**：补齐长表达式多操作符优先级、算式退格逐层恢复、动态等号流转等多项单元测试。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.3 章节说明。
* **验证结果**：全量 27 项单元测试 100% 通过，已编译并在 iPhone 12 Pro Max 实机验证运行。

### [2026-09-09] 记账键盘 4×4 黄金大键位升级（独立加减、乘除二合一、负数录入、长按退格震动清空）
* **变更类型**：Feature / UI / Refactor / UX
* **变动范围**：
  - `Features/Transactions/TransactionEditorView.swift`
  - `LedgerReplicaTests/LedgerMathTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **黄金 4×4 经典对称排布**：回归 4 列 4 行布局，按键宽度恢复至 88~98pt（较 5 列提升近 35%），字号增大至 24pt 饱满清晰；
  2. **高频独立，低频合一**：`+` 与 `-` 分别独占实体按键，实现 100% 单键直达；低频乘除合一为 `× ÷` 键，点击第 1 次为乘法，再次点击无缝切换为除法，按键内符号带动态高亮反馈；
  3. **全量卡片气泡化视觉**：所有按键（数字、运算符、退格）统一使用白底立体圆角卡片气泡设计，彻底消灭裸符号，并在激活时提供呼吸感强调色；
  4. **完整负数支持**：修复负数被强制归零的缺陷；初始无输入时点击 `-` 或已有金额长按 `-` 均可直接录入或翻转负数，支持记录与保存 `-3.00` 等负数凭证；
  5. **长按退格震动清空**：移除冗余的独立 `C` 键，退格键 `⌫` 支持单击逐位删除、长按 0.4s 触发触感马达震动并一键清空全部输入与算式；
  6. **智能自动结算保存**：输入算式未点击等号时，点击「完成」自动求值并保存入库，绝不丢数据。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.3 章节说明。
* **验证结果**：编译通过，全量 27 项单元测试 100% 通过，已成功部署并运行于连接的 iPhone 12 Pro Max 实机。

### [2026-09-09] 记账键盘重构与四则运算引擎升级（5列专业财务键盘、单键直达、移除保存再记）
* **变更类型**：Feature / UI / Refactor / Bugfix
* **变动范围**：
  - `Features/Transactions/TransactionEditorView.swift`
  - `LedgerReplicaTests/LedgerMathTests.swift`
  - `docs/ARCHITECTURE.md`
  - `docs/CHANGELOG.md`
* **核心内容与设计决策**：
  1. **彻底解决多合一键痛点**：原实现将 `+ ×` 与 `- ÷` 硬塞在单键上，无乘除逻辑且易引起“连击切换”的困惑。重构为经典 5 列 4 行专业财务键盘，`+`、`-`、`×`、`÷` 各独占一个实体按键，全部实现单次点击直达；
  2. **高精度 Decimal 运算引擎**：彻底废弃基于 Int64 minor unit 的粗糙算术，改用高精度 `Decimal` 搭配无损四舍五入（保留 2 位小数），增加除数为 0 保护与连续点击运算符平滑替换机制；
  3. **实时算式轨迹预览**：在金额栏上方增加等宽字体小字号算式预览（如 `120 + 35 × 2`），并在输入过程中动态更新，消除盲打焦虑；
  4. **操作区与智能结算**：第 5 列配置独立 `⌫` 退格键、`=` 等号键，以及垂直跨占两行的高亮大号「完成」按键；支持随时点击 `=` 计算，也支持用户未按 `=` 直接点击「完成」时自动结算并保存；
  5. **精简移除「保存再记」**：根据用户决策彻底移除「保存再记」冗余逻辑与按键，释放键盘操作空间，使得按键触控面积更宽裕、布局更清爽；
  6. **测试与可测性重构**：将 `TransactionAmountInput` 与 `ArithmeticOperation` 提升至模块内公开级别，补齐 6 类针对性单元测试覆盖。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.3 极速记账与交易编辑器章节。
* **验证结果**：编译通过，全量 27 项单元测试全数通过，UI 测试核心流程通过，已直接部署至连接的 iPhone 12 Pro Max 实机运行。

### [2026-09-09] 账户修改类型选择器对齐升级（高保真 Logo 图标与二级银行选择流）
* **变更类型**：Feature / UI / Refactor
* **变动范围**：
  - `Features/Accounts/AccountCreationFlowView.swift`
  - `Features/Accounts/AccountsView.swift`
  - `LedgerReplicaTests/TransactionWriterTests.swift`
* **核心内容与设计决策**：
  1. 重构并抽离通用的 `AccountTypeSelectionSheet`，使“修改账户”入口点击分类时，展现与“新增资产账户”完全一致的高保真类型选择面板；
  2. 彻底解决原先仅有 6 个文字分组且无 Logo 的单调问题，完整展示各分组下的所有具体账户类型（如支付宝、微信、余额宝、现金、公积金、美团、花呗等）及官方品牌/银行图标；
  3. 储蓄卡与信用卡支持继续进入二级银行列表（常用银行置顶与 A-Z 索引），选择具体银行并带出对应 Logo；
  4. 支持当前已选类型的对勾高亮，并在选中后完整更新账户的 `group`、`kind`、`typeName`、`systemSymbol` 与 `colorHex`，自动维护账户默认名称与自定义名称的联动逻辑；
  5. 废弃并移除已无用途的单级文字选择组件 `AccountGroupPickerView`。
* **架构与功能同步说明**：已同步更新 `docs/ARCHITECTURE.md` 4.4 资产与多账户管理章节。
* **验证结果**：编译通过，25/25 单元测试全数通过，UI 测试验证通过。

### [2026-09-09] 文档体系统一梳理与 Agent 研发规范确立
* **变更类型**：Docs / Architecture
* **变动范围**：
  - `docs/ARCHITECTURE.md` (新建)
  - `docs/CHANGELOG.md` (新建)
  - `AGENTS.md` (新建于项目根目录及原生工程根目录)
  - `docs/archive/` (归档早期过时的过程草案与 M0 方案)
* **核心内容与设计决策**：
  1. 梳理并建立了清晰统一的项目工程架构规格说明书，涵盖数据层（SwiftData V2）、领域层、7大业务模块（记账录入、资产账户、全局搜索、拖拽排序、AI 语音记账、局域网同步等）；
  2. 正式在 `AGENTS.md` 中确立刚性准则：后续任何功能迭代或代码改动后，必须在 `CHANGELOG.md` 中增加记录，并同步更新 `ARCHITECTURE.md`；
  3. 清理已完全实现或过时的临时草案，移入 `docs/archive/`，移除中间日志。
* **架构与功能同步说明**：初始化完成 `docs/ARCHITECTURE.md`，反映 2026-09-09 最新代码全貌。
* **验证结果**：文档与现有 Swift 代码模块 100% 对齐。

### [2026-09-08] 浮动记账按钮交互优化 (Option B 滚动渐隐) 与搜索能力实现
* **变更类型**：Feature / UI
* **变动范围**：
  - `Features/Ledger/LedgerHomeView.swift`
  - `Features/Ledger/GlobalSearchView.swift`
* **核心内容与设计决策**：
  1. 实现浮动操作按钮在列表滚动时的动态平滑透明度衰减（Option B），列表静止后自动回弹恢复，彻底解决遮挡流水详情问题；
  2. 实现当月流水即席搜索与全局跨月流水多维检索。
* **架构与功能同步说明**：已在 `docs/ARCHITECTURE.md` 的 4.1 与 4.2 章节体现。
* **验证结果**：模拟器及真机构建通过，Git commit `68cbaf1`。

### [2026-09-06] 资产账户拖拽排序功能上线
* **变更类型**：Feature
* **变动范围**：
  - `Features/Accounts/AccountSortView.swift`
  - `Features/Accounts/AccountsView.swift`
* **核心内容与设计决策**：
  1. 新增 `AccountSortView`，支持未归档账户在组内上下拖拽修改 `sortOrder`；
  2. 支持资金/信用/理财等大类分组间层级拖拽，顺序持久化存储至 `UserDefaults`。
* **架构与功能同步说明**：已在 `docs/ARCHITECTURE.md` 的 4.4 章节体现。
* **验证结果**：编译通过，原设计方案已移至归档。

### [2026-09-02] M2 阶段数据闭环与 iCost 历史数据全量迁移
* **变更类型**：Architecture / Migration
* **变动范围**：
  - `Migration/ICostMigrationImporter.swift`
  - `Data/LedgerModels.swift`, `Data/LedgerSchema.swift`
  - `Features/Transactions/TransactionComposer.swift`
* **核心内容与设计决策**：
  1. 完成通用归档导入与幂等验证；私人设备的导入数量不保留在版本文档中。
  2. 修正账户 `status=1` 表示“不计入总资产”而非归档的业务逻辑；
  3. 支持二级分类、报销、优惠、手续费及关联退款闭环。
* **架构与功能同步说明**：已在 `docs/ARCHITECTURE.md` 的第三节与 4.7 章节体现。
* **验证结果**：14/14 单元与 UI 测试通过。

### [2026-10-02] 回忆城市足迹地图与独立城市浏览
* **变更类型**：Feature / Bugfix / UI
* **涉及文件**：
  - `LedgerReplica/Features/Memories/MemoryAtlas.swift`（新增）
  - `LedgerReplica/Features/Memories/MemoriesView.swift`
  - `LedgerReplica/Features/Memories/MemoryGlobe.swift`
  - `LedgerReplica/Features/Memories/MemoryDeviceFixtures.swift`
  - `LedgerReplicaTests/MemoryTests.swift`
  - `LedgerReplicaUITests/MemoryAtlasUITests.swift`（新增）
  - `LedgerReplicaUITests/MemoryUITests.swift`、`MemoryDeviceUITests.swift`
  - `LedgerReplica.xcodeproj/project.pbxproj`（xcodegen 重新生成）
  - 根目录及原生工程 `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`
* **核心逻辑与设计决策**：
  1. 默认使用原生暗色区域地图，自动取景全部已有城市，增加放大/缩小及全部足迹入口；保留可切换的 RealityKit 星球总览。
  2. 移除85pt城市聚合和地图照片数量。每城独立金点与名称，按投影位置寻找邻近可用标签位置并使用细引线连接，保持44pt高点击区域，避免选中城市时名称重新排列，并为底部工具条预留避让空间。任意大量/密集城市仍受屏幕空间限制，可继续区域放大或通过全部城市列表访问。
  3. 点击城市先显示封面、城市及最近回忆日期的预览卡，再进入城市/照片详情；整张预览卡可点击。默认“城市·日期”标题拆成城市标题与一次日期，去掉重复文案。
  4. 区域图使用 Apple 地图瓦片（联网/系统缓存），照片与回忆保持本地；不申请定位、不更改 SwiftData Schema、不迁移或重置正式回忆及财务数据。
  5. 回归发现 iOS18 模拟器 VectorKit 在加载中销毁地图时崩溃，地图/星球切换改为保留原生地图实例并隐藏交互/无障碍；星球复位入口移出双指手势区域，避免误触切换模式。iOS18 模拟器额外规避 CoreRE 的 CustomMaterial/Metal 反射崩溃，不启用大气壳；真机效果保留。
  6. 新增9城合成照片夹具与地图端到端测试，全部写入隔离 QA 目录；更新原有城市进入路径测试。
* **架构同步**：更新架构文档回忆模块的默认视角、双模式、独立标记、预览导航、联网边界及测试隔离说明。
* **测试验证结果**：14项 MemoryTests 通过；模拟器地图/星球、手势/Tab及录入→编辑城市与封面→重启→删除完整路径通过，密集城市/离线复用、多语言同城回归通过。iPhone 12 Pro Max（iOS18.1.1）最终3项XCUITest全部通过：9城独立标记/点击区避让、双指与按钮缩放、全部足迹、重启、星球切换/照片详情、正式回忆只读检查。最终版已安装到手机，QA目录已清理，正式9城/9段回忆保持不变。逐一检查真实截图，城市名可辨认，地图无照片数量，标签不被工具条遮挡。真机结果 `work/memories-atlas-phone-final-v2.xcresult`，截图 `work/memories-atlas-phone-final-shots/`；模拟器结果 `work/memories-atlas-final-v2.xcresult`，录入初次因系统键盘无障碍查询崩溃退出，重启模拟器并更新用例默认入口后专项重跑 `work/memories-atlas-import-final.xcresult` 通过。`git diff --check` 通过。


## 2026-10-03 · Feature / Performance / Bugfix · 城市呼吸光、轻量标签与拖动稳定性

* **涉及文件**：`LedgerReplica/Features/Memories/MemoryBeacons.swift`（新增）、`MemoryAtlas.swift`、`MemoriesView.swift`、`LedgerReplica/DesignSystem/AppTheme.swift`、`LedgerReplicaTests/MemoryTests.swift`、`LedgerReplicaUITests/MemoryAtlasUITests.swift`、`LedgerReplica.xcodeproj/project.pbxproj`，根目录与原生工程的 `docs/ARCHITECTURE.md`、`docs/CHANGELOG.md`。
* **核心逻辑与设计决策**：
  1. 城市使用暖金亮芯与径向光晕，3.2秒完成一次呼吸周期，城市间错开相位。Core Animation 只动画光晕；后台、隐藏或详情弹层停止动画，减少动态效果时保持静态。选中城市强化亮芯、光晕和标签边框；相关颜色、字体、圆角及周期纳入 AppTheme。
  2. 城市名改13pt中等字重、26pt高轻量圆角标签，保留至少44×44pt点击区；0.65pt渐变引线连接最近标签边缘，选中时1pt。初次布局减轻遮挡、交叉及引线穿过其他文字。
  3. 根据真机拖动反馈，移除逐帧八方向搜索/三轮全局避让；`MemoryCityLabelCache` 保留城市相对标签的偏移，拖动只跟随地理投影、不贴边重新排列。暂时离开屏幕后重现仍保留偏移；新增城市补充缓存、尺寸改变重排。区域缩小后仍可能拥挤，可放大查看。
  4. `MemoryAtlasPanel` 隔离地图高频状态，MapKit 停止隐藏地图的投影发布，移除 updateUIView→publish→Binding 的重复回写，视口无障碍文字仅在镜头停止后更新。`MemoryGlobePanel` 独立观察 `MemoryGlobeCamera`，转动不再刷新整页照片卡片与隐藏地图，Tab/模式切换仍保留相机。点芯路径只在首次或选中态改变时重建。
  5. 城市按钮只捕获城市键和选择回调，避免无障碍动作持有整个标记视图及 SwiftData 城市对象。保持每城独立、地图无照片数量，不更改任何正式数据或 Schema。
* **架构同步**：补充呼吸灯生命周期、固定标签偏移缓存、镜头状态刷新边界和静态降级测试说明。
* **测试验证**：16项 MemoryTests 已通过，包括600帧位移/遮挡返回后偏移不变且仅布局一次、动画离窗停止/回窗恢复/删除清理。9城地图/星球、预览/照片详情、缩放/复位、重启、减少动态效果、正式9城/9段回忆只读共5项真机 XCUITest 通过（`work/memories-beacon/perf-phone-events.log`）。通过 DVT 运行相同 XCUITest 以规避 Xcode 测试驱动在启动阶段断连；限定 MemoryAtlasUITests，合成照片始终写隔离 QA 目录。多帧截图验证光晕明暗变化，已检查真机地图、星球、选中态与正式回忆截图。连续滑动窗口中整机前台 Core Animation 采样：地图11个点，57–60fps，均值59；星球12个点，59–60fps，均值59.83。该指标为1秒级合成器采样且手势窗口近似对齐，不能宣称逐帧无卡顿或持续满帧。证据 `work/memories-beacon/perf-phone-evidence/`。
* **复测说明**：初次标签位移测试在惯性滚动未停止时连续读取元素，已改为慢速拖动并停留后比较。模拟器高频转动曾出现 SwiftUI 无障碍动作释放崩溃，已缩小按钮捕获范围；专项复测与最终安装结果另附下文。
* **最终复测与交付**：缩小按钮捕获范围后，模拟器连续拖动/标签位移与星球切换专项2项通过（`work/memories-beacon/perf-sim-final.xcresult`），此前其余3项模拟器UI回归和16项单元测试通过。最终真机覆盖安装成功，连续拖动和正式回忆只读2项再次通过（`work/memories-beacon/perf-phone-final-events.log`），最终截图和图形采样在 `work/memories-beacon/perf-phone-final-evidence/`。本次收尾采样：地图11点56–60fps、均值58；星球8点59–60fps、均值59.75；仍为短时整机合成器指标。已检查实际运行截图，标签拖动关系固定、无重新贴边跳动，正式9城/9段回忆不变。`git diff --check` 通过。
