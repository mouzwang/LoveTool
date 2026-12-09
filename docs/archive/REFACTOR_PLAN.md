# 爱情工具箱（LoveTool）整体重构方案

> **状态**：阶段 0–5 已执行完毕（2026-12-09）。阶段 6（真机验证）与阶段 7（远程改名、删旧目录、清理 `ni/work/`）**尚未执行**。
> 落地结论已沉淀进 `docs/ARCHITECTURE.md` 4.18 与 `docs/CHANGELOG.md` 2026-12-09 条目。
> **批准日期**：2026-12-09
> **用户决策**：
> 1. 一起重构（结构重整 + 引入工具注册表）
> 2. 在原仓库开新分支继续提交（保留 31 个提交的历史）
> 3. 远程仓库改名 `MeowLedger` → `LoveTool`
> 4. 旧目录直接删除
> 5. 重构跑通后清理 `ni/work/`（**必须记得做**）
>
> **重要前提（用户 2026-12-09 明确）**：手机上的 app 已不再使用，历史数据可以全部丢弃。
> 后续从随手记重新导出一份数据，由 AI 协助导入。因此**所有运行时标识都可以改**，
> 不再有「改了会丢手机数据」的约束。
>
> **追加决策（2026-12-09，用户确认）**：
> 6. 删除 `Migration/ICostMigrationImporter.swift` 及对应测试（数据来源已明确为随手记）
> 7. **整体删除** `AppBootstrapper` 里 6 个一次性数据修复（含两个通用完整性修复
>    `icost.sqlite-integrity.v3` / `icost.transaction-integrity.v2`）。
>    ⚠️ 已向用户说明：删掉完整性修复会降低数据库异常时的自愈能力，用户确认接受。
>    连带删除 `PersistentStoreRepairTests.swift` 中相关断言。
> 8. 其余未尽事项按方案默认建议执行。

---

## 零、为什么重构

项目最早是复刻 iCost 的记账软件，后来演变成「爱情工具箱」多工具 app，
但命名和结构都还停留在「记账软件」阶段：

| 层次 | 现在的名字 | 应改为 |
|---|---|---|
| 仓库目录 | `icost-native` | `love-tool` ✅ 已建 |
| Xcode 工程 / target | `LedgerReplica` | `LoveTool` |
| 测试 target | `LedgerReplicaTests` / `LedgerReplicaUITests` | `LoveToolTests` / `LoveToolUITests` |
| Bundle ID | `com.yusir.ledgerreplica` | `com.yusir.lovetool` |
| App Group | `group.com.yusir.ledgerreplica.growth` | `group.com.yusir.lovetool` |
| URL Scheme | `ledgerreplica://` | `lovetool://` |
| Bonjour 服务 | `_ledgerreplica._tcp` | `_lovetool._tcp` |
| UserDefaults 前缀 | `icost.*`（16 个 key） | `lovetool.*` 或按新设计重定 |
| 桌面组件 | `GrowthWidget`（只服务一个工具） | `LoveToolWidget`（为多工具组件留位） |
| launchd 任务 | `com.yusir.ledgerreplica.auto-resign` | `com.yusir.lovetool.auto-resign` |
| 状态/日志目录 | `LedgerReplicaAutoResign` | `LoveToolAutoResign` |
| GitHub 远程 | `mouzwang/MeowLedger` | `mouzwang/LoveTool` |

结构问题：

- `Features/` 下 11 个目录里，**7 个属于记账**（Ledger / Accounts / Statistics /
  Transactions / Recurring / QuickEntry / AIAssistant），回忆和成长挤在后面，
  层级上仍是「记账 app 顺便塞了别的」。
- 工具箱首页 `ToolboxView.swift` 里 `ToolboxTool` 是**硬编码枚举**，
  加第 4 个工具要改首页代码（switch 分支 + allCases）。
- 文件名与类型名反了：`RootView.swift` 里是 `LedgerToolView`，
  `ToolboxView.swift` 里是 `RootView`（已修正方向：文件改名对齐类型名）。
- `Migration/ICostMigrationImporter.swift` 是 iCost 时代的一次性迁移，
  数据已重置后不再需要。

---

## 一、现状基线（2026-12-09 实测，动手前务必复核）

**仓库**：`/Users/yusir/my_project/love-tool`
- 分支 `main`，31 个提交，HEAD `1caf3e7 docs: record authorized privacy history cleanup`
- 远程 `origin` = `git@github.com:mouzwang/MeowLedger.git`
- 仓库级 git 身份：`user.name=mouzwang` / `user.email=mouzwang@qq.com`（覆盖全局公司身份）
- 工作区干净，无未提交改动
- 体积 86M（已排除 2.1G 的 `.build/` 构建缓存）

**代码量**（Swift，约 31k 行）：

| 模块 | 文件数 | 行数 |
|---|---|---|
| `Features/AIAssistant` | 7 | 3846 |
| `Features/Transactions` | 3 | 3939 |
| `Features/Ledger` | 4 | 2416 |
| `Features/Accounts` | 3 | 2028 |
| `Features/Memories` | 12 | 1823 |
| `Features/QuickEntry` | 9 | 1488 |
| `Features/Growth` | 10 | 1282 |
| `Features/Recurring` | 4 | 1070 |
| `Features/Settings` | 4 | 599 |
| `Features/Root` | 2 | 389 |
| `Features/Statistics` | 1 | 75 |
| `App` | 2 | 761 |
| `Sync` | 6 | 1618 |
| `Migration` | 4 | 1163 |
| `Domain` | 3 | 835 |
| `Data` | 3 | 557 |
| `DesignSystem` | 1 | 337 |
| `SharedGrowth` | 2 | 95 |
| `LedgerReplicaTests` | 16 | 4114 |
| `LedgerReplicaUITests` | 16 | 2498 |
| `TestSupport` | 1 | 50 |
| `GrowthWidget` | 1 | 27 |

**标识污染范围**（不含 `project.pbxproj` 和 `qa/`）：
- `LedgerReplica` 出现在 **26 个文件**
- `ledgerreplica` 出现在 **19 个文件**
- `icost.` 出现在 **8 个文件**
- `_ledgerreplica` 出现在 **2 个文件**
- `@testable import LedgerReplica` 在 **16 个测试文件**

**关键标识位置（逐一改）**：

| 标识 | 位置 |
|---|---|
| App Group | `LedgerReplica/LedgerReplica.entitlements`、`GrowthWidget/GrowthWidget.entitlements`、`project.yml`(2处)、`LedgerReplica/SharedGrowth/GrowthWidgetSnapshot.swift:16`、`scripts/verify_growth_signing.py:12` |
| URL Scheme | `LedgerReplica/Info.plist`（CFBundleURLSchemes）、`Features/Growth/AskGrowthIntent.swift:55`、`Features/Growth/GrowthQuickQuestions.swift:10`、`SharedGrowth/GrowthWidgetSnapshot.swift:11` |
| Bonjour | `LedgerReplica/Info.plist`（NSBonjourServices）、`Sync/BonjourSync.swift:13` |
| 快捷方式 type | `LedgerReplica/Info.plist`（`com.yusir.ledgerreplica.quick-entry`） |
| 快捷指令文件 | `LedgerReplica/Resources/*.shortcut` 三个文件**内嵌 bundle id**，必须用 `scripts/shortcuts/build_growth_shortcut.py` 重新生成 |
| target / scheme / bundle id | `project.yml`（`name`、3 个 target、`PRODUCT_BUNDLE_IDENTIFIER`、`PRODUCT_NAME`、`TEST_HOST`、`TEST_TARGET_NAME`） |

**launchd 自动续签现状**：
- 标签 `com.yusir.ledgerreplica.auto-resign`，已加载于 `gui/501`
- 当前指向**旧路径** `/Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native/scripts/auto_resign.sh`
- 签名到期 **2026-12-15 23:24:45**；剩余 48 小时窗口约在 **12-13 23:24** 触发
- 状态文件 `~/Library/Application Support/LedgerReplicaAutoResign/state`
- `scripts/auto_resign.sh` 里写死默认值：`SCHEME=LedgerReplica`、`BUNDLE_ID=com.yusir.ledgerreplica`、
  `APP_PATH=.../LedgerReplica.app`、`DEVICE_ID=00008101-000A30201E78001E`、`TEAM_ID=KXXSZPWFTF`

**其他事实**：
- `qa/` 17 张截图（30M，git 追踪）：是开发期 UI 改版对比图，**无任何脚本引用** → 删
- `LedgerReplica/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` 存在
- `design-qa.md` 引用的 iCost 参考图在 `ni/work/icost-ledger-audit-20260902/`（4.6M，第三方 app 截图）
- `ni/docs/`：`ARCHITECTURE.md`、`CHANGELOG.md`（与仓库 `docs/` 逐字节一致）、
  `ledger-split-and-optimization-execution-plan.md`（一致）、`code-review-and-optimization-proposal.md`（独有）、
  `archive/` 下 5 个文档（含《iCost 复刻工程进度说明》）
- `ni/` 根目录：`update_changelog.py`（写死旧路径）、logo 源文件若干、`result.json`、`icost_product_intro.md`
- `ni/work/` **5.4G**：DerivedData、真机截图、xcresult、审计报告、**真实账本数据库备份**

---

## 二、目标结构

```
my_project/love-tool/
├── LoveTool.xcodeproj/            # xcodegen 生成，不手工改
├── LoveTool/                      # 主 app
│   ├── App/                       # 启动引导、容器注入
│   ├── Core/                      # 【新增】跨工具基础设施
│   │   ├── Theme/                 # AppTheme.swift（自 DesignSystem）
│   │   ├── ToolRegistry/          # 【新增】工具注册表
│   │   └── Database/              # 容器、Schema（自 Data/ + DatabaseProvider）
│   ├── Domain/                    # LedgerMath、领域枚举
│   ├── Sync/                      # 局域网同步
│   ├── Migration/                 # 只留随手记导入
│   ├── Assets.xcassets/
│   ├── Resources/
│   └── Features/
│       ├── Toolbox/               # 工具箱首页（渲染注册表，不硬编码工具）
│       ├── Ledger/                # 记账工具（合并 7 个旧目录）
│       │   ├── Accounts/
│       │   ├── Transactions/
│       │   ├── Statistics/
│       │   ├── Recurring/
│       │   ├── QuickEntry/
│       │   └── AIAssistant/
│       ├── Memories/              # 回忆
│       └── Growth/                # 改进自己
├── LoveToolTests/  LoveToolUITests/  TestSupport/
├── LoveToolWidget/                # 自 GrowthWidget 改名
├── docs/  scripts/
├── project.yml  AGENTS.md  README.md
```

### 工具注册表设计

现在 `ToolboxView.swift` 里 `ToolboxTool` 是硬编码枚举，加工具要改首页 switch。
改为每个工具自注册：

```swift
protocol ToolboxTool {
    static var id: String { get }            // "ledger" / "memories" / "growth"
    static var title: String { get }         // 「记账」
    static var subtitle: String { get }
    static var symbol: String { get }        // SF Symbol
    static var tint: Color { get }
    static var prefersDarkAppearance: Bool { get }
    static func makeView(isActive: Bool) -> AnyView
}

enum ToolRegistry {
    static let all: [any ToolboxTool.Type] = [LedgerTool.self, MemoriesTool.self, GrowthTool.self]
}
```

首页只遍历 `ToolRegistry.all` 渲染卡片和视图，**加新工具 = 新增文件夹 + 注册一行**，
不改首页代码。

---

## 三、执行阶段

每个阶段结束必须能编译通过（`xcodebuild ... build`），失败不进入下一阶段。

### 阶段 0：准备 ✅
- [x] 在 `love-tool` 建分支 `refactor/lovetool`（从 `main`）
- [x] 复核第一节基线数据（文件数、标识位置）
- [x] 确认 Xcode 账号 / Personal Team `KXXSZPWFTF` 仍有效
- [x] **提醒用户**：改 Bundle ID 后手机上会是全新 app，需要重新信任证书

### 阶段 1：工程与 target 改名（不移动文件） ✅
- [ ] `project.yml`：`name: LoveTool`，3 个 target 改名，bundle id、`PRODUCT_NAME`、
  `TEST_HOST`、`TEST_TARGET_NAME`、scheme、entitlements 路径全部改
- [ ] 目录 `LedgerReplica/` → `LoveTool/`、`LedgerReplicaTests/` → `LoveToolTests/`、
  `LedgerReplicaUITests/` → `LoveToolUITests/`、`GrowthWidget/` → `LoveToolWidget/`
  （用 `git mv` 保留历史）
- [ ] entitlements 文件改名
- [ ] 16 个测试文件 `@testable import LedgerReplica` → `LoveTool`
- [ ] `xcodegen generate` + 编译验证

### 阶段 2：运行时标识改名 ✅
- [ ] App Group：`group.com.yusir.ledgerreplica.growth` → `group.com.yusir.lovetool`（5 处）
- [ ] URL Scheme：`ledgerreplica://` → `lovetool://`（Info.plist + 3 处 Swift）
- [ ] Bonjour：`_ledgerreplica._tcp` → `_lovetool._tcp`（Info.plist + BonjourSync.swift）
- [ ] 快捷方式 type：`com.yusir.ledgerreplica.quick-entry` → `com.yusir.lovetool.quick-entry`
- [ ] `icost.*` UserDefaults key → `lovetool.*`（8 个文件）
- [ ] `scripts/verify_growth_signing.py` 的 group 常量
- [ ] 重新生成 3 个 `.shortcut`（`scripts/shortcuts/build_growth_shortcut.py`）
- [ ] 编译验证

### 阶段 3：结构重整 + 工具注册表 ✅
- [ ] 建 `Core/`，把 `DesignSystem/AppTheme.swift`、`Data/`、`DatabaseProvider` 归位
- [ ] `Features/Ledger/` 下建 6 个子目录，`git mv` 7 个旧目录进去
- [ ] `Features/Root/` → `Features/Toolbox/`，文件名对齐类型名
- [ ] 实现 `ToolboxTool` 协议 + `ToolRegistry`，改造首页为注册表驱动
- [ ] 3 个工具各写一个 `XxxTool: ToolboxTool` 适配器
- [ ] 编译 + 跑全部单元测试

### 阶段 4：死代码清理 ✅
- [ ] 删 `qa/`（30M 截图，17 个文件）
- [ ] 删 `Migration/ICostMigrationImporter.swift` + `LedgerReplicaTests/ICostMigrationImporterTests.swift`
      ✅ 已确认删除。连带清理 `AppBootstrapper.swift` 里的调用与 import
- [ ] **整体删除 6 个一次性数据修复**（`AppBootstrapper.swift`）：
      ✅ 已确认删除，理由：数据已重置，修复对象不存在；保留「修不存在的数据」的代码是负担。
      - `accountStatusSemanticsRepairKey` = `icost.account-status-semantics.v1`
      - `transactionIntegrityRepairKey` = `icost.transaction-integrity.v2`
      - `legacyDiscountRepairKey` = `icost.legacy-discount.v1`
      - `accountGroupRepairKey` = `icost.account-groups.v2`
      - `expenseIncomeColorsRepairKey` = `icost.expense-income-colors.v1`
      - `repairKey` = `icost.sqlite-integrity.v3`（通用 SQLite 完整性）
      - `swiftDataRepairKey` = `icost.transaction-integrity.v2`（与上面第 2 项同 key）
      连带删除 `LedgerReplicaTests/PersistentStoreRepairTests.swift` 中对应断言。
      ⚠️ 用户已知悉并接受：删除后数据库异常时不再有启动自愈。
- [ ] `design-qa.md`：归档或删（其参考图在 `ni/work/`，重构后路径失效）
- [ ] 编译 + 全部测试

### 阶段 5：脚本与文档 ✅
- [ ] `scripts/auto_resign.sh`：`SCHEME`、`BUNDLE_ID`、`APP_PATH` 默认值改名；
  `DEVICE_ID` / `TEAM_ID` 改为从环境变量或配置文件读（长期运维需要）
- [ ] `scripts/install_auto_resign.sh`：标签改 `com.yusir.lovetool.auto-resign`
- [ ] 重装 launchd 任务，指向新路径，`--dry-run` 验证
- [ ] `AGENTS.md`：标题、目录结构、构建指令改名；**新增《命名约定》一节**，
  说明哪些标识是历史包袱、为什么保留
- [ ] `README.md` 改名
- [ ] 34 处硬编码绝对路径 → `file:///Users/yusir/my_project/love-tool/...`
- [ ] `docs/ARCHITECTURE.md`：目录结构章节、4.13 自动续签章节、4.15 工具箱章节同步
- [ ] `docs/CHANGELOG.md`：追加本次重构记录（AGENTS.md 强制要求）
- [ ] 归档 `ni/docs/` 独有文档到 `docs/archive/`：
      `code-review-and-optimization-proposal.md` + `archive/` 下 5 个
- [ ] 编译 + 全部测试

### 阶段 6：真机验证（AGENTS.md 要求：禁止让用户当测试员）
- [ ] 模拟器跑完整单元测试 + UI 测试
- [ ] 真机构建 + 安装到 iPhone
- [ ] 截图自检工具箱首页、三个工具入口
- [ ] 验证随手记导入流程可用（用合成测试数据，不导入真实数据）

**阶段 0–5 实际结果（2026-12-09）**：编译成功；单元测试 137/137 通过；UI 测试 54 项中 10 项失败，已在 `main` 用同样条件复现确认全部为既有失败（非本次引入），尚未修复。完整记录见 `docs/CHANGELOG.md` 2026-12-09 条目。

### 阶段 7：远程与收尾
- [ ] **提醒用户**在 GitHub 改仓库名 `MeowLedger` → `LoveTool`
- [ ] 改本地 remote URL
- [ ] 合并分支到 `main` 并推送
- [ ] 删除旧目录 `/Users/yusir/Documents/Codex/2026-08-30/ni/outputs/icost-native`
      ⚠️ **删除前必须确认**：launchd 任务已指向新路径，且新路径续签实测通过
- [ ] **清理 `ni/work/`（5.4G）** ← 用户明确要求，重构跑通后必须做
      ⚠️ **删除前必须确认**：里面有真实账本数据库备份（33M store + 9.7M realm + 21M 迁移 JSON），
      删了无法恢复；用户已说数据可从随手记重新导，但要最后再确认一次
- [ ] 删除本方案文件（落地结论已沉淀进 `docs/ARCHITECTURE.md`），
      或移入 `docs/archive/`

---

## 四、需要用户手动做的事（AI 做不了）

1. **GitHub 改仓库名**：`mouzwang/MeowLedger` → `mouzwang/LoveTool`
2. **App Group**：改 bundle id 后需确认新 App Group 能自动创建（Personal Team 通常可由
   Xcode `-allowProvisioningUpdates` 自动处理，若失败需手动在开发者后台建）
3. **iPhone**：新 bundle id 是全新 app，需要重新信任证书
   （设置 → 通用 → VPN 与设备管理）
4. **旧 app 卸载**：手机上的旧「爱情工具箱」可自行删除
5. **随手记导出**：用户导出数据后交给 AI 导入

---

## 五、风险与回滚

| 风险 | 缓解 |
|---|---|
| 改 target 名导致编译大面积失败 | 阶段 1 结束即编译；失败就 `git checkout` 回该阶段 |
| App Group 自动创建失败 | 先单独验证构建 + 签名，失败则暂缓阶段 2 |
| 误删有用代码 | 全程在新分支，旧 `main` 不动；每阶段可回滚 |
| 旧目录删除后 launchd 指向失效 | 删旧目录**必须**在 launchd 重装并实测通过之后 |
| `ni/work/` 5.4G 误删 | 最后一步，且删前再次向用户确认 |
| 上下文丢失 | 本文件即恢复点；每阶段完成后更新本文件的勾选状态 |

**回滚**：任何阶段失败 → `git checkout refactor/lovetool` 回到上一阶段提交，
或 `git checkout main` 回到重构前状态（旧目录在阶段 7 前一直保留）。
