# 喵喵记账 (LedgerReplica) 源码全面审查与架构优化方案书

> **后续执行文档**：本文件保留为 2026-09-27 的初始审查提案，其中部分事实判断和优先级已由代码及真实设备数据复核修正。正式实施以 [`ledger-split-and-optimization-execution-plan.md`](./ledger-split-and-optimization-execution-plan.md) 为准。

> **文档状态**：评审提案 (Review Proposal)  
> **编写日期**：2026-09-27  
> **基线代码**：`outputs/icost-native/LedgerReplica` (Swift 5.9+ / iOS 17.0+)  
> **针对对象**：人类架构师、技术评审委员会及协作 AI Agent（Codex、Antigravity、Claude 等）

---

## 目录

- [一、 审查概述与系统评估](#一-审查概述与系统评估)
- [二、 核心架构缺陷与数据持久化问题 (P0/P1)](#二-核心架构缺陷与数据持久化问题-p0p1)
  - [2.1 数据孤岛：TransactionMetadataStore 采用磁盘 JSON 存储脱离数据库](#21-数据孤岛transactionmetadatastore-采用磁盘-json-存储脱离数据库)
  - [2.2 状态外置反模式：Account.groupRaw 存放在 UserDefaults](#22-状态外置反模式accountgroupraw-存放在-userdefaults)
  - [2.3 SwiftData VersionedSchema 伪版本化规范问题](#23-swiftdata-versionedschema-伪版本化规范问题)
  - [2.4 ModelContainer 外部直接操作裸 SQLite 的锁死风险](#24-modelcontainer-外部直接操作裸-sqlite-的锁死风险)
- [三、 核心财务逻辑严谨性与数据隔离漏洞 (P0)](#三-核心财务逻辑严谨性与数据隔离漏洞-p0)
  - [3.1 浮点数直接计算与零元校验违规（直接违反 AGENTS.md 刚性红线）](#31-浮点数直接计算与零元校验违规直接违反-agentsmd-刚性红线)
  - [3.2 多账本隔离漏洞：资产大盘跨账本混加与新建账户错位归属](#32-多账本隔离漏洞资产大盘跨账本混加与新建账户错位归属)
  - [3.3 账本克隆主线程阻塞与看门狗强杀风险](#33-账本克隆主线程阻塞与看门狗强杀风险)
- [四、 UI/UX 假数据占位与未闭环体验 (P1/P2)](#四-uiux-假数据占位与未闭环体验-p1p2)
  - [4.1 资产首页硬编码“总借入”与“总借出”假数据](#41-资产首页硬编码总借入与总借出假数据)
  - [4.2 首页“收支日历”空白占位](#42-首页收支日历空白占位)
  - [4.3 统计页面 (StatisticsView) 全模块伪实现](#43-统计页面-statisticsview-全模块伪实现)
  - [4.4 设置中心大量“待接入”空壳列表](#44-设置中心大量待接入空壳列表)
  - [4.5 全局深色模式 (Dark Mode) 完全缺失](#45-全局深色模式-dark-mode-完全缺失)
- [五、 AI 智能助手与语音识别模块缺陷 (P1)](#五-ai-智能助手与语音识别模块缺陷-p1)
  - [5.1 LLM 历史消息截断引发 400 Bad Request](#51-llm-历史消息截断引发-400-bad-request)
  - [5.2 `<think>` 标签流式分片边界解析 Bug](#52-think-标签流式分片边界解析-bug)
  - [5.3 语音输入硬件路由变更与系统中断无容灾保护](#53-语音输入硬件路由变更与系统中断无容灾保护)
- [六、 局域网同步与并发安全隐患 (P1)](#六-局域网同步与并发安全隐患-p1)
  - [6.1 同步真空：图片附件、标签与退款元数据无法跨设备同步](#61-同步真空图片附件标签与退款元数据无法跨设备同步)
  - [6.2 ChangeJournal.localHandlers 跨线程无锁数据竞态](#62-changejournallocalhandlers-跨线程无锁数据竞态)
  - [6.3 周期记账规则：非自动入账逻辑悬空与状态失联](#63-周期记账规则非自动入账逻辑悬空与状态失联)
- [七、 性能瓶颈与代码整洁度治理 (P2)](#七-性能瓶颈与代码整洁度治理-p2)
  - [7.1 巨型单体文件严重违背单一职责原则](#71-巨型单体文件严重违背单一职责原则)
  - [7.2 根视图 ZStack 常驻导致常态内存与无效重绘放大](#72-根视图-zstack-常驻导致常态内存与无效重绘放大)
  - [7.3 全局搜索全库反序列化重建开销](#73-全局搜索全库反序列化重建开销)
- [八、 实施路线图与验收标准 (Phased Roadmap)](#八-实施路线图与验收标准-phased-roadmap)

---

## 一、 审查概述与系统评估

本次源码审查覆盖了喵喵记账（`LedgerReplica`）全部模块的 Swift 源码，涉及数据持久化（SwiftData）、财务计算（LedgerMath）、UI 渲染（SwiftUI）、AI 智能助理、Bonjour 局域网 P2P 同步、数据迁移清洗以及后台任务脚本。

### 综合健康度评估
1. **优势领域**：
   - 基础记账流转采用类双式记账模型驱动，流水入账与分录（`Posting`）联动机制清晰；
   - 随手记 Excel 导入引擎（`SuishoujiImporter.swift`）具备极佳的安全性（zlib 内存防炸弹保护、SHA-256 防重、严格小数解析、快照级影响预演与完全幂等撤回）；
   - 自定义 4×4 算式键盘（`TransactionEditorView.swift`）交互体验完善，覆盖实时汇总、公式追踪与操作数退格恢复。
2. **主要痛点与短板**：
   - **数据孤岛严重**：部分重要元数据脱离数据库，存储于磁盘独立 JSON 或 `UserDefaults`；
   - **多账本隔离不彻底**：资产大盘和 AI 助手未严格隔离多账本数据；
   - **占位伪实现偏多**：借贷卡片直接硬编码金额、统计页图表未接入、收支日历与 18 个设置项未打通；
   - **部分边界健壮性不足**：快捷记账存在浮点运算违规、LLM 历史截断存在 400 风险、全局广播存在多线程竞态。

---

## 二、 核心架构缺陷与数据持久化问题 (P0/P1)

### 2.1 数据孤岛：TransactionMetadataStore 采用磁盘 JSON 存储脱离数据库
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Transactions/TransactionEditorView.swift:49-291`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Transactions/TransactionEditorView.swift)
* **代码实况**：
  ```swift
  enum TransactionMetadataStore {
      private static let directoryName = "LedgerMetadata"
      private static let recordsDirectoryName = "Records"
      ...
      private static func metadataURL(for entryID: UUID) throws -> URL {
          try baseDirectory()
              .appendingPathComponent(recordsDirectoryName, isDirectory: true)
              .appendingPathComponent("\(entryID.uuidString).json")
      }
  }
  ```
* **问题诊断**：
  1. 交易的关键业务与财务属性（附件图片路径 `imagePaths`、标签 `tags`、关联退款 ID `relatedEntryID`、关联退款金额 `relatedAmountMinor`、转账手续费 `feeMinor`、立减优惠 `discountMinor`）完全脱离了 SwiftData 实体，存储在沙盒 `LedgerMetadata/Records/<UUID>.json` 的独立 JSON 文件中。
  2. **严重 I/O 性能隐患**：为了计算一笔账单的已退款金额，`buildRefundIndex()` 必须使用 `FileManager.default.contentsOfDirectory` 遍历扫描全量 JSON 文件并逐个反序列化。每次新增或修改任何交易都会调用 `invalidateRefundIndex()` 触发全盘扫描。在历史账目达到上万笔时，每次保存记账都会带来巨大的磁盘 I/O 负载。
  3. **数据一致性脱节**：SwiftData 针对实体的数据库事务回滚（Rollback）无法回滚磁盘上的 JSON 文件；且数据备份、清除或导入撤回时，极易产生孤儿文件与脏数据。
* **建议重构方案**：
  在 SwiftData 体系中新建 `TransactionMetadataRecord` 实体或扩展 `LedgerEntry` 关系，将元数据正式收编为数据库实体，彻底废弃按 UUID 分割的磁盘 JSON 方案。

---

### 2.2 状态外置反模式：Account.groupRaw 存放在 UserDefaults
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Data/LedgerModels.swift:53-56`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Data/LedgerModels.swift)、[`outputs/icost-native/LedgerReplica/Domain/LedgerEnums.swift:100-141`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Domain/LedgerEnums.swift)
* **代码实况**：
  ```swift
  // LedgerModels.swift
  var groupRaw: String? {
      get { AccountGroupStore.rawValue(for: id) }
      set { AccountGroupStore.set(newValue, for: id) }
  }

  // LedgerEnums.swift
  enum AccountGroupStore {
      private static let defaultsKey = "icost.account-group-values.v1"
      ...
  }
  ```
* **问题诊断**：
  1. `Account` 模型的 `groupRaw` 计算属性委托给了 `AccountGroupStore`，本质是将 `[accountID.uuidString: rawValue]` 序列化存入 `UserDefaults`。
  2. **核心业务实体属性外置**：属于核心实体属性的“账户分组”（资金/信用/充值/理财/应收/应付）脱离了数据库持久化。
  3. **生命周期不一致**：当账户在数据库中被删除或撤回时，`UserDefaults` 中的映射字典无法自动级联清理；用户通过 iTunes / Finder 备份或通过局域网同步到新设备时，分组配置会全数丢失。
* **建议重构方案**：
  在下一个 Schema 迁移版本中，将 `groupRaw` 转为 `Account` 真正的 `@Model` 存储属性，并编写一步式平滑迁移器，将 `UserDefaults` 中的旧数据读出并写入实体字段，随后废弃 `AccountGroupStore`。

---

### 2.3 SwiftData VersionedSchema 伪版本化规范问题
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Data/LedgerSchema.swift:1-61`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Data/LedgerSchema.swift)
* **代码实况**：
  ```swift
  enum LedgerSchemaV2: VersionedSchema {
      static var versionIdentifier = Schema.Version(2, 0, 0)
      static var models: [any PersistentModel.Type] {
          [Ledger.self, Account.self, LedgerEntry.self, Posting.self, LedgerCategory.self, ImportReceipt.self]
      }
  }
  ```
* **问题诊断**：
  1. `LedgerSchemaV2`、`LedgerSchemaV3`、`LedgerSchemaV4` 的 `models` 列表全部直接引用顶层的非版本化类（`Ledger.self`, `Account.self` 等），未按 Apple SwiftData 规范在各 Schema 枚举内部声明嵌套的模型版本定义（如 `LedgerSchemaV2.Account: PersistentModel`）。
  2. 这导致所有历史 Schema 版本实际上指向的都是当前代码最新的类定义，使 `SchemaMigrationPlan` 失去了真正的结构隔离能力。在执行轻量迁移或实体变动时，极易引发底层 CoreData 校验告警：
     `CoreData: error: Attempting to retrieve an NSManagedObjectModel version checksum while the model is still editable. This may result in an unstable verison checksum.`
* **建议重构方案**：
  严格按照 SwiftData 规范维护真正的版本化模型类，确保各版本的 Checksum 稳定不可变。

---

### 2.4 ModelContainer 外部直接操作裸 SQLite 的锁死风险
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Data/DatabaseProvider.swift:12`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Data/DatabaseProvider.swift)、[`outputs/icost-native/LedgerReplica/App/AppBootstrapper.swift:448-526`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/App/AppBootstrapper.swift)
* **代码实况**：
  ```swift
  // DatabaseProvider.swift
  let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), migrationPlan: LedgerMigrationPlan.self)
  try PersistentStoreIntegrityRepair.runIfNeeded()
  return container
  ```
* **问题诊断**：
  1. `DatabaseProvider` 在初始化完 `ModelContainer` 之后，立即调用 `PersistentStoreIntegrityRepair.runIfNeeded()`。
  2. 该方法使用 `sqlite3_open_v2` 打开物理 store 文件，发起 `BEGIN IMMEDIATE` 事务并执行原生的 raw SQL 批量更新和删除。
  3. 当 `ModelContainer` 已经启动并且拥有活跃的连接池与缓存时，绕过 SwiftData 直接向底层 SQLite 写入或删除数据，极易破坏 SwiftData 内存对象图（Object Graph）的一致性，且若时序交错存在 WAL 锁死（Database is locked）风险。
* **建议重构方案**：
  将历史完整性修复逻辑重构为基于独立后台 `ModelContext` 执行的标准 SwiftData 操作，或在 `ModelContainer` 初始化**之前**执行底层修复。

---

## 三、 核心财务逻辑严谨性与数据隔离漏洞 (P0)

### 3.1 浮点数直接计算与零元校验违规（直接违反 AGENTS.md 刚性红线）
* **严重级别**：P0 (刚性研发规范违规)
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/QuickEntry/QuickEntrySheet.swift:344-346, 378`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/QuickEntry/QuickEntrySheet.swift)
* **代码实况**：
  ```swift
  guard let amountDouble = Double(amountString), amountDouble > 0 else { return }
  let minorAmount = Int64(round(amountDouble * 100))
  ...
  do {
      try TransactionWriter.save(draft: draft, in: modelContext)
      ...
  } catch {
      // Silently log; could add error alert in future
  }
  ```
* **问题诊断**：
  1. **直接违反规范红线**：`AGENTS.md` 和 `ARCHITECTURE.md` 明确规定：“涉及金额计算必须通过 `LedgerMath` / `MoneyValue`，杜绝直接使用 Double 浮点做简单等值比较或换算”。此处采用 `Double(amountString)` 和 `round(...)`，存在二进制浮点精度舍入漂移隐患。
  2. **破坏零元流水支持**：`amountDouble > 0` 守卫封死了 0 元记账功能，与项目核心规范中声明的“支持 0 元金额流水（0元购、赠品打卡、无费转账）”相互违背。
  3. **静默吞咽异常**：`saveEntry()` 底部的 `catch` 块没有任何 UI 提示或错误弹窗，保存失败时界面毫无反应，用户误以为已保存。
* **建议重构方案**：
  1. 统一采用 `MoneyValue.minorUnits(from: amountString, allowsNegative: false)` 进行解析；
  2. 放宽校验至 `minorAmount >= 0`；
  3. 增加错误提示 Alert 与触觉警告反馈。

---

### 3.2 多账本隔离漏洞：资产大盘跨账本混加与新建账户错位归属
* **严重级别**：P0
* **核心源码**：
  - 资产视图：[`Features/Accounts/AccountsView.swift:6-9`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift)
  - 新增账户：[`Features/Accounts/AccountCreationFlowView.swift:416-422`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Accounts/AccountCreationFlowView.swift)
  - AI 助手：[`Features/AIAssistant/AILedgerToolExecutor.swift:403-410`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/AIAssistant/AILedgerToolExecutor.swift)
* **代码实况**：
  ```swift
  // AccountsView.swift
  @Query(
      filter: #Predicate<Account> { account in !account.isArchived },
      sort: \Account.sortOrder
  ) private var accounts: [Account]

  // AccountCreationFlowView.swift
  let ledger: Ledger
  if let existing = ledgers.first(where: { !$0.isArchived }) {
      ledger = existing
  } else { ... }
  ```
* **问题诊断**：
  1. **资产大盘混账**：`AccountsView` 中的 `@Query` 过滤条件为 `!account.isArchived`，完全没有匹配 `activeLedgerID`！当用户创建了多个账本（如“日常账本”与“公司专账”）并克隆/新增了账户时，资产首页将所有账本的账户混杂展示在一起，计算出的“净资产”、“总资产”、“总负债”跨账本混加，破坏了账本隔离设计。
  2. **新建账户归属失控**：`AccountCreationFlowView` 新建账户时，直接采用 `ledgers.first(where: { !$0.isArchived })`，而不是当前活跃账本 `ActiveLedgerManager.shared.activeLedgerID`。在多账本环境下，新账户极易被错误挂载到其他账本上。
  3. **AI 助手跨账本混淆**：`AILedgerToolExecutor.systemPrompt` 和 `list_accounts` / `list_categories` 全量拉取数据库中所有账本的账户与分类拼装给 LLM，导致大模型容易使用非当前活跃账本的分类与账户来记账。
* **建议重构方案**：
  1. `AccountsView` 查询条件绑定当前活跃账本 `activeLedgerID`（或提供账本切换器）；
  2. `AccountCreationFlowView` 注入并使用 `ActiveLedgerManager.shared.resolveActiveLedger(in:)`；
  3. AI 提示词与工具执行严格收敛至当前活跃账本范围。

---

### 3.3 账本克隆主线程阻塞与看门狗强杀风险
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift:331-391`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Ledger/LedgerManager.swift)
* **代码实况**：
  ```swift
  @Observable
  @MainActor
  final class ActiveLedgerManager {
      ...
      // scope == .fullData 时克隆全部流水
      let allEntries = (try? context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt)]))) ?? []
      for oldEntry in sourceEntries {
          ...
          context.insert(newEntry)
          for oldPosting in oldEntry.postings { ... context.insert(newPosting) }
          let meta = TransactionMetadataStore.load(for: oldEntry)
          if ... { _ = try? TransactionMetadataStore.save(meta, for: newEntry.id) }
      }
  }
  ```
* **问题诊断**：
  1. `ActiveLedgerManager` 标记为 `@MainActor`，账本克隆逻辑在主线程直接运行。
  2. 当用户选择“全量数据复制（含全部流水）”时，如果历史账目较多（如导入随手记后的数千至上万笔账单），在主线程循环执行上万次模型实例化、分录插入以及磁盘 JSON 读取与写入。
  3. 这将导致主线程长时间掉帧死锁（卡顿 10~30 秒），极易触发 iOS 系统的看门狗机制强杀进程（Exception Code: 0x8badf00d）。
* **建议重构方案**：
  将克隆引擎移至后台 `Task.detached`，通过独立的后台 `ModelContext` 分批执行（如每批 500 笔保存一次并释放内存），并在前端呈现进度条。

---

## 四、 UI/UX 假数据占位与未闭环体验 (P1/P2)

### 4.1 资产首页硬编码“总借入”与“总借出”假数据
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift:89-92, 249-270`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Accounts/AccountsView.swift)
* **代码实况**：
  ```swift
  // AccountsView.swift
  HStack(spacing: 12) {
      BorrowCard(title: "总借入", symbol: "arrow.down", tint: AppTheme.expense)
      BorrowCard(title: "总借出", symbol: "arrow.up", tint: AppTheme.income)
  }
  ...
  private struct BorrowCard: View {
      let title: String
      let symbol: String
      let tint: Color

      var body: some View {
          ...
          Text(title).font(.system(size: 13)).foregroundStyle(.secondary)
          Text("¥0.00").font(.system(size: 15, weight: .bold)) // ⚠️ 写死 ¥0.00
      }
  }
  ```
* **问题诊断**：
  资产首页净资产卡片正下方展示的核心借贷看板——“总借入”与“总借出”，金额被彻底硬编码为 `Text("¥0.00")`，没有任何数据绑定！即使用户在应用中建立了大量应收账户（借出给他人）或应付账户（借入款项、贷款），此卡片也永远显示为 0.00。
* **建议重构方案**：
  在 `AccountsView` 中统计归属 `.payable`（应付账户）的真实欠款总额作为“总借入”，统计归属 `.receivable`（应收账户）的待收总额作为“总借出”，真实反映借贷资产。

---

### 4.2 首页“收支日历”空白占位
* **严重级别**：P2
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift:150-159`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Ledger/LedgerHomeView.swift)、[`outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift:108-113`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift)
* **代码实况**：
  ```swift
  struct CalendarPlaceholderView: View {
      var body: some View {
          ContentUnavailableView("收支日历", systemImage: "calendar", description: Text("日历数据联动将在主功能迭代中接入。"))
              .navigationTitle("收支日历")
      }
  }
  ```
* **问题诊断**：首页顶部操作栏醒目的“收支日历”胶囊按钮，点击跳转进入的是一个没有任何交互的空占位页面。
* **建议重构方案**：基于 `SwiftUI.DatePicker` 或网格日历组件，展示当月每天的收支小圆点与收支差额，点击具体日期跳转或筛选当日流水。

---

### 4.3 统计页面 (StatisticsView) 全模块伪实现
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Statistics/StatisticsView.swift:1-66`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Statistics/StatisticsView.swift)
* **代码实况**：
  ```swift
  Picker("统计周期", selection: $period) {
      ForEach(["周", "月", "年", "全部", "范围"], id: \.self) { Text($0) }
  }
  ...
  Button("筛选") {} // ⚠️ 空闭包
  ...
  Image(systemName: "chart.bar")
  Text(entries.isEmpty ? "暂无统计数据" : "图表计算将在统计迭代中补齐")
  ```
* **问题诊断**：
  1. 底部三大主 Tab 之一的“统计”模块几乎处于空壳状态；
  2. 周期切换（周/月/年/全部/范围）完全不触发数据重查，查询范围死锁在当月；
  3. “筛选”按钮点击无响应；
  4. 图表区无任何图表，仅有一行“图表计算将在统计迭代中补齐”的静态占位文本。
* **建议重构方案**：
  1. 引入与周、月、年时间跨度联动的动态查询；
  2. 使用 Apple 原生 `Charts` 框架实现支出分类环形占比图与收支趋势柱状图。

---

### 4.4 设置中心大量“待接入”空壳列表
* **严重级别**：P2
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift:15-24, 84-102`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Settings/SettingsView.swift)
* **问题诊断**：
  1. 设置页中规划了多达 18 个设置项（密码保护、账单导出、截图导入、语音快记、报销功能、货币和汇率、资产设置、统计设置、模板设置、退款设置、存钱功能、记账位置、账单图片、时间设置、备份与恢复、效率、个性化、外观），全部为只读不可点击的“待接入”文本；
  2. 顶部头像与“您的名字”无法点击修改，缺乏真实的个人偏好配置。
* **建议重构方案**：
  收敛设置项，优先将已有代码能力的模块（如已写好 OCR 逻辑但未暴露入口的“截图导入”、已有基础的“账单导出”与“货币设置”）落地上屏，隐藏完全未开发的功能，保持页面清爽与高质量交付。

---

### 4.5 全局深色模式 (Dark Mode) 完全缺失
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/DesignSystem/AppTheme.swift:10`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/DesignSystem/AppTheme.swift) 及全局 30+ 处 `.background(.white)`
* **问题诊断**：
  1. 背景底色写死为固定浅灰 `#F5F5F6`，卡片与行背景大量硬编码为 `.background(.white)`；
  2. 一旦用户系统开启深色模式（Dark Mode），SwiftUI 文本自适应反转为白色，而卡片依然保持硬编码纯白，直接导致大面积出现极其严重的“白底白字”完全无法阅读的视觉崩溃。
* **建议重构方案**：
  重构 `AppTheme` 颜色系统，使用 `Color(uiColor: .systemBackground)` 与 `Color(uiColor: .secondarySystemGroupedBackground)` 等语义动态色彩，全面支持浅色与深色自适应。

---

## 五、 AI 智能助手与语音识别模块缺陷 (P1)

### 5.1 LLM 历史消息截断引发 400 Bad Request
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/AIAssistant/AIAssistantSession.swift:241-249`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/AIAssistant/AIAssistantSession.swift)
* **代码实况**：
  ```swift
  private func trimmedAPIHistory() -> [AIAssistantMessage] {
      guard apiMessages.count > maxHistoryMessages else { return apiMessages }
      let system = apiMessages.first { $0.role == "system" }
      let recent = apiMessages.suffix(maxHistoryMessages - 1)
      var result: [AIAssistantMessage] = []
      if let system { result.append(system) }
      result.append(contentsOf: recent)
      return result
  }
  ```
* **问题诊断**：
  在 OpenAI / DeepSeek / 硅基流动等遵循标准 Chat Completion 协议的模型端点中，如果 Assistant 消息携带了 `tool_calls`，其紧随其后的必须是具有相同 `tool_call_id` 的 Tool 结果消息。
  当前代码通过 `apiMessages.suffix(maxHistoryMessages - 1)` 进行粗暴截断，一旦截断位置刚好切碎了 Tool 调用对（例如保留了孤立的 Tool 消息，或者保留了带 `tool_calls` 的 Assistant 消息却丢掉了后续的 Tool 消息），接口将立即拒绝请求并报错 HTTP 400：
  `"Invalid parameter: messages with role 'tool' must be preceded by an assistant message with a tool_call with the same id"`，导致长会话彻底死锁无法恢复。
* **建议重构方案**：
  重构 `trimmedAPIHistory()`，以 `user` 角色作为合法切分锚点，且必须对 `tool_calls` 与 `toolResult` 进行成对校验与保留。

---

### 5.2 `<think>` 标签流式分片边界解析 Bug
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/AIAssistant/AILLMClient.swift:97-120`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/AIAssistant/AILLMClient.swift)
* **问题诊断**：
  代码使用 `text.contains("<think>")` 判断思考标签起始与闭合。在 SSE 流式分片中，由于网络数据包边界的任意性，`<think>` 标签极常被跨 chunk 拆分（例如 chunk A 收到 `<thi`，chunk B 收到 `nk>`）。
  当前无状态的逐 chunk 字符串匹配会导致标签漏识，未能正确进入思考状态，进而导致原始 `<think>` 标签和模型思考链泄露到主界面对话文本中。
* **建议重构方案**：
  引入字符级滑动缓冲窗口（Sliding Buffer），确保多字符标签的安全跨包识别。

---

### 5.3 语音输入硬件路由变更与系统中断无容灾保护
* **严重级别**：P2
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/AIAssistant/AIVoiceInputController.swift:70-100`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/AIAssistant/AIVoiceInputController.swift)
* **问题诊断**：
  1. `inputNode.installTap` 在系统音频硬件采样率异常（如 AirPods 断连、接入车载蓝牙）时，可能因为采样率不匹配抛出未经捕获的崩溃；
  2. 未监听 `AVAudioSession.routeChangeNotification` 与 `AVAudioSession.interruptionNotification`，来电或切换 App 后录音引擎静默中断，无任何状态恢复机制。
* **建议重构方案**：
  增加音频路由变更通知监听与安全重试，保障极端硬件切换时的容错率。

---

## 六、 局域网同步与并发安全隐患 (P1)

### 6.1 同步真空：图片附件、标签与退款元数据无法跨设备同步
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Sync/ChangeJournal.swift:310-348`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Sync/ChangeJournal.swift)、[`outputs/icost-native/LedgerReplica/Sync/SyncApplier.swift:64-75`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Sync/SyncApplier.swift)
* **问题诊断**：
  1. Bonjour P2P 同步协议（`EntrySnapshot`）仅同步了基础字段和分录，并未包含存放在磁盘 JSON 中的 `TransactionMetadata`（发票票据图片、标签体系、退款关联 ID）；
  2. **严重业务断裂**：用户在 iPhone 上记账并附带了发票照片和自定义标签，同步到 iPad 之后，发票图片和标签全部凭空消失；
  3. `RecurringRule`（周期记账规则实体）完全没有接入 `ChangeJournal`，用户在多端配置的定期记账规则无法同步。
* **建议重构方案**：
  将元数据与附件二进制传输协议整合进同步引擎；并将 `RecurringRule` 纳入 `ChangeJournal` 增量操作日志。

---

### 6.2 ChangeJournal.localHandlers 跨线程无锁数据竞态
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Sync/ChangeJournal.swift:5, 229`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Sync/ChangeJournal.swift)、[`outputs/icost-native/LedgerReplica/Sync/SyncEngine.swift:185`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Sync/SyncEngine.swift)
* **代码实况**：
  ```swift
  enum ChangeJournal {
      static var localHandlers: [(ChangeEnvelope) -> Void] = []
      ...
      for handler in localHandlers { handler(envelope) }
  }
  ```
* **问题诊断**：
  `static var localHandlers` 是一个全局静态闭包数组，没有任何并发锁保护。后台线程（如随手记后台导入、周期记账后台补偿任务）写入交易时均会调用 `append` 遍历此数组，而主线程注册监听时又会修改该数组。在 Swift 并发诊断（Strict Concurrency Checking）下存在典型的数据竞态（Data Race）与内存崩溃隐患。
* **建议重构方案**：
  使用 `NSLock` 或 Actor 进行广播监听者的并发隔离保护。

---

### 6.3 周期记账规则：非自动入账逻辑悬空与状态失联
* **严重级别**：P1
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Recurring/RecurringRuleEngine.swift:283-306`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Recurring/RecurringRuleEngine.swift)
* **代码实况**：
  ```swift
  if !alreadyExists && rule.isAutoCommit {
      let draft = TransactionDraft(...)
      try TransactionWriter.save(draft: draft, in: context)
      totalCreated += 1
  }
  rule.lastExecutedAt = dueDate
  rule.updatedAt = .now
  ```
* **问题诊断**：
  当用户设置周期规则 `isAutoCommit == false`（希望到期后弹出通知，由用户手动核对并确认记账）时：
  1. 引擎在到期检查时不创建流水，却直接把 `rule.lastExecutedAt` 推进到了当前到期时间！
  2. 此时系统中根本没有类似“待确认周期账单清单”的缓冲池供用户查阅与补录；
  3. 由于 `totalCreated == 0`，甚至不会触发 `context.save()`；这导致未自动记账的规则处于不可知状态。
* **建议重构方案**：
  对于非自动记账规则，生成“待确认记账草稿（Pending Item）”并呈现在首页顶部提醒卡片中，用户点击后确认入账或忽略，完成后再推进 `lastExecutedAt`。

---

## 七、 性能瓶颈与代码整洁度治理 (P2)

### 7.1 巨型单体文件严重违背单一职责原则
* **严重级别**：P2
* **代码现状**：
  - `TransactionEditorView.swift`：**2,717 行**（充斥着编辑器、算术键盘、二级分类抽屉、账户选择、详情页、退款页、`TransactionWriter` 写入引擎与 `TransactionMetadataStore` 磁盘存储）
  - `AccountsView.swift`：**1,452 行**
  - `AIAssistantView.swift`：**1,489 行**
* **负面影响**：
  SwiftUI 声明式大闭包严重增加 Xcode 增量编译负担（单个文件类型检查可耗时数秒），导致代码耦合严重，难以编写独立的单元测试与 Mock 验证。
* **建议重构方案**：
  按特性与职责拆分，将领域写入器（`TransactionWriter`）、键盘（`TransactionKeypadView`）、金额计算状态机（`TransactionAmountInput`）抽取为独立 Swift 文件。

---

### 7.2 根视图 ZStack 常驻导致常态内存与无效重绘放大
* **严重级别**：P2
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Root/RootView.swift:113-127`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Root/RootView.swift)
* **代码实况**：
  ```swift
  ZStack {
      LedgerHomeView(...)
          .opacity(selectedTab == .ledger ? 1 : 0)
      AccountsView(...)
          .opacity(selectedTab == .assets ? 1 : 0)
      StatisticsView()
          .opacity(selectedTab == .statistics ? 1 : 0)
  }
  ```
* **问题诊断**：
  三个 Tab 全量常驻内存，使用 `.opacity()` 进行显隐。即使处于账本页，后台流水写入也会驱动资产页与统计页内部的 `@Query` 不断发起查询与虚拟视图树计算，浪费主线程 CPU 与电量。
* **建议重构方案**：
  改用符合标准 SwiftUI 惰性加载生命周期的 Tab 结构，避免不可见页面的持续无效计算。

---

### 7.3 全局搜索全库反序列化重建开销
* **严重级别**：P2
* **核心源码**：[`outputs/icost-native/LedgerReplica/Features/Ledger/GlobalSearchView.swift:79-200`](file:///Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/LedgerReplica/Features/Ledger/GlobalSearchView.swift)
* **问题诊断**：
  任何流水变动都会导致搜索索引全量失效（`invalidate()`）。用户点击搜索时，引擎全量拉取库中所有已确认流水并深拷贝为数万个 `SearchEntrySnapshot` 结构体常驻内存，产生瞬时 CPU 尖峰与数十兆内存开销。
* **建议重构方案**：
  引入基于 SwiftData Predicate 的原生分页查询，或增量更新内存搜索快照，杜绝全库拉取。

---

## 八、 实施路线图与验收标准 (Phased Roadmap)

建议将优化分为四个渐进阶段，严格遵守 `AGENTS.md` 的零缺陷与端到端自动化测试验证红线：

```mermaid
flowchart TD
    P1[Phase 1: 核心财务严谨性与数据隔离修复 - P0] --> P2[Phase 2: 数据模型规范化与数据孤岛治理 - P1]
    P2 --> P3[Phase 3: AI 助手与同步引擎稳定性加固 - P1]
    P3 --> P4[Phase 4: 假数据清除与全功能闭环体验补齐 - P2]
```

### Phase 1：核心财务严谨性与数据隔离修复 (最高优先级 / P0)
1. **彻底修复 `QuickEntrySheet` 浮点数违规与零元记账**：
   - 移除 `Double(amountString)` 与 `round()` 运算，统一替换为 `MoneyValue.minorUnits(from: amountString)`；
   - 放开 `amountDouble > 0` 限制，支持保存 0 元流水；
   - 增加保存失败的错误提示与触觉警告反馈。
2. **修复资产大盘多账本隔离漏洞**：
   - 在 `AccountsView` 中引入当前活跃账本过滤（仅聚合归属当前活跃账本的账户）；
   - 在 `AccountCreationFlowView` 中绑定 `ActiveLedgerManager.shared.activeLedgerID`，杜绝账户错位关联。
3. **修复 AI 工具执行器的多账本数据渗透**：
   - 将 `AILedgerToolExecutor.systemPrompt` 与 `list_accounts` / `list_categories` 严格收敛至当前活跃账本。
4. **消除主线程大账本克隆死锁风险**：
   - 将 `cloneLedgerData` 移至后台任务，通过分批异步克隆并提供进度指示，防止主线程卡死。

### Phase 2：数据模型规范化与数据孤岛治理 (P1)
1. **消除 `UserDefaults` 账户分组存储**：
   - 在 `LedgerSchemaV5` 中将 `groupRaw` 正式收编为 `Account` 的持久化字段；
   - 编写平滑迁移引擎，废弃 `AccountGroupStore`。
2. **将交易元数据收编为数据库实体**：
   - 将 `TransactionMetadataStore` 磁盘 JSON 中的核心财务信息（退款关联、手续费、立减优惠）与标签纳入 SwiftData 实体；
   - 消除每次退款索引重建遍历整个磁盘目录的 I/O 恶性开销。
3. **修复 `ChangeJournal.localHandlers` 线程竞态**：
   - 使用 `NSLock` 对广播监听数组进行并发读写保护。

### Phase 3：AI 助手与局域网同步稳定性加固 (P1)
1. **修复 LLM 工具消息截断 400 Bug**：
   - 优化 `trimmedAPIHistory()`：在截断消息历史时，以 `user` 角色为安全切分边界；成对校验与保留 `tool_calls` 与 `toolResult`。
2. **增强 `<think>` 标签流式解析健壮性**：
   - 引入流式字符滑动缓冲窗口，跨 chunk 安全识别 `<think>` 与 `</think>` 标签。
3. **扩展局域网同步覆盖范围**：
   - 增加周期记账规则 `RecurringRule` 的增量同步支持；
   - 将交易元数据纳入同步协议包。

### Phase 4：假数据清除与全功能闭环体验补齐 (P2)
1. **消除资产首页硬编码假数据**：
   - 改造 `BorrowCard`，从资产库中动态聚合计算所有应付账户（`.payable`）欠款总额作为“总借入”，聚合应收账户（`.receivable`）待收总额作为“总借出”。
2. **补齐统计 Tab 页面**：
   - 实现统计周期（周/月/年/范围）与日期的联动过滤；
   - 接入 iOS 原生 `Charts` 框架，绘制收入与支出分类占比环形图及收支柱状趋势图，移除空白占位。
3. **解耦巨型单体文件**：
   - 将 `TransactionEditorView.swift` 拆解为独立的 `TransactionWriter.swift`、`TransactionAmountInput.swift`、`TransactionKeypadView.swift`、`TransactionDetailView.swift`。
4. **适配深色模式 (Dark Mode)**：
   - 重构 `AppTheme` 基础语义色彩，消灭 30+ 处写死的 `.background(.white)`。

---

## 质量保障与验收标准 (Zero User-QA Policy)

依照 `AGENTS.md` 刚性研发规范，任何上述优化在落地执行时，均须达成以下验收条件：
1. **单元测试 100% 通过**：全量运行 `LedgerReplicaTests` 确保既有 71+ 个财务及迁移断言无回归。
2. **端到端自动化 UI 测试 (XCUITest)**：
   - 对修改的交互路径（如快捷记账 0 元入账、资产大盘总借入/总借出动态刷新、多账本账户切换）编写完备的自动化用例；
   - 在真实 iOS 模拟器/真机上跑通断言，捕获实际运行截图核验视觉排版与暗色模式表现。
3. **架构与日志文档即刻同步**：
   - 在 `docs/CHANGELOG.md` 中记录改动详情；
   - 同步更新 `docs/ARCHITECTURE.md` 对应模块规格。
