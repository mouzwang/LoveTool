import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class RecurringRuleTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV4.self),
            configurations: configuration
        )
        context = container.mainContext
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
        try super.tearDownWithError()
    }

    func testMonthlyRecurringRuleCalculatesMissedDatesCorrectly() {
        let calendar = Calendar.current
        var startComponents = DateComponents()
        startComponents.year = 2026
        startComponents.month = 6
        startComponents.day = 1
        startComponents.hour = 0
        let startDate = calendar.date(from: startComponents)!

        var nowComponents = DateComponents()
        nowComponents.year = 2026
        nowComponents.month = 9
        nowComponents.day = 11
        nowComponents.hour = 12
        let now = calendar.date(from: nowComponents)!

        let rule = RecurringRule(
            name: "房租",
            kind: .expense,
            amountMinor: 300_000,
            categoryName: "住房",
            accountName: "招商银行",
            frequency: .monthly,
            frequencyValue: 15,
            executionHour: 9,
            executionMinute: 0,
            startDate: startDate
        )

        let dueDates = RecurringRuleEngine.calculateDueDates(rule: rule, from: startDate, to: now, calendar: calendar)

        XCTAssertEqual(dueDates.count, 3, "6月1日到9月11日之间应有 6/15、7/15、8/15 共 3 次执行")

        for date in dueDates {
            let comp = calendar.dateComponents([.month, .day, .hour], from: date)
            XCTAssertEqual(comp.day, 15)
            XCTAssertEqual(comp.hour, 9)
        }
    }

    func testWeeklyRecurringRuleCalculatesMissedDates() {
        let calendar = Calendar.current
        var startComponents = DateComponents()
        startComponents.year = 2026
        startComponents.month = 9
        startComponents.day = 1
        startComponents.hour = 0
        let startDate = calendar.date(from: startComponents)!

        var nowComponents = DateComponents()
        nowComponents.year = 2026
        nowComponents.month = 9
        nowComponents.day = 22
        nowComponents.hour = 12
        let now = calendar.date(from: nowComponents)!

        // Weekly on Friday (weekday = 6)
        let rule = RecurringRule(
            name: "周五犒劳",
            kind: .expense,
            amountMinor: 10_000,
            categoryName: "餐饮",
            accountName: "微信钱包",
            frequency: .weekly,
            frequencyValue: 6,
            executionHour: 18,
            executionMinute: 0,
            startDate: startDate
        )

        let dueDates = RecurringRuleEngine.calculateDueDates(rule: rule, from: startDate, to: now, calendar: calendar)
        XCTAssertEqual(dueDates.count, 3, "9月1日到9月22日之间应有 3 个周五")

        for date in dueDates {
            XCTAssertEqual(calendar.component(.weekday, from: date), 6)
            XCTAssertEqual(calendar.component(.hour, from: date), 18)
        }
    }

    func testNextDueDateCalculation() {
        let calendar = Calendar.current
        var refComponents = DateComponents()
        refComponents.year = 2026
        refComponents.month = 9
        refComponents.day = 10
        refComponents.hour = 10
        let refDate = calendar.date(from: refComponents)!

        let rule = RecurringRule(
            name: "宽带费",
            kind: .expense,
            amountMinor: 10_000,
            categoryName: "日用",
            accountName: "支付宝",
            frequency: .monthly,
            frequencyValue: 15,
            executionHour: 9,
            executionMinute: 0,
            startDate: refDate
        )

        let nextDue = RecurringRuleEngine.nextDueDate(for: rule, from: refDate, calendar: calendar)
        XCTAssertNotNil(nextDue)

        if let nextDue {
            let comp = calendar.dateComponents([.year, .month, .day, .hour], from: nextDue)
            XCTAssertEqual(comp.year, 2026)
            XCTAssertEqual(comp.month, 9)
            XCTAssertEqual(comp.day, 15)
            XCTAssertEqual(comp.hour, 9)
        }
    }

    func testCatchUpExecutesIdempotentlyAndUpdatesBalances() throws {
        let calendar = Calendar.current
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "F6B51F",
            openingBalanceMinor: 1_000_000, // 10,000 元
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        var startComp = DateComponents()
        startComp.year = 2026
        startComp.month = 8
        startComp.day = 1
        let startDate = calendar.date(from: startComp)!

        var nowComp = DateComponents()
        nowComp.year = 2026
        nowComp.month = 9
        nowComp.day = 11
        let now = calendar.date(from: nowComp)!

        // Monthly on 15th, 3000 元
        let rule = RecurringRule(
            name: "房租",
            kind: .expense,
            amountMinor: 300_000,
            categoryName: "住房",
            accountName: "招商银行",
            accountID: account.id,
            note: "房东微信转账",
            frequency: .monthly,
            frequencyValue: 15,
            executionHour: 9,
            startDate: startDate,
            isAutoCommit: true,
            isEnabled: true,
            ledger: ledger
        )
        context.insert(rule)
        try context.save()

        // 1. First catch-up run: should catch up 8/15
        let createdCount = try RecurringRuleEngine.catchUp(in: context, now: now)
        XCTAssertEqual(createdCount, 1, "应生成 8月15日 的一笔房租流水")

        // Verify balance decreased by 3000 元 (from 10000 to 7000)
        let currentBalance = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
        XCTAssertEqual(currentBalance, 700_000, "扣款后余额应为 7000 元")

        // Verify rule.lastExecutedAt updated
        XCTAssertNotNil(rule.lastExecutedAt)
        if let last = rule.lastExecutedAt {
            XCTAssertEqual(calendar.component(.month, from: last), 8)
            XCTAssertEqual(calendar.component(.day, from: last), 15)
        }

        // Verify generated LedgerEntry
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.count, 1)
        let entry = entries[0]
        XCTAssertEqual(entry.amountMinor, 300_000)
        XCTAssertTrue(entry.note.contains("房租"))
        XCTAssertEqual(calendar.component(.month, from: entry.occurredAt), 8)
        XCTAssertEqual(calendar.component(.day, from: entry.occurredAt), 15)

        // 2. Second catch-up run: idempotent, should NOT duplicate
        let secondRunCount = try RecurringRuleEngine.catchUp(in: context, now: now)
        XCTAssertEqual(secondRunCount, 0, "再次执行应幂等防重，不产生任何新增流水")

        let entriesAfter = try context.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entriesAfter.count, 1)
        XCTAssertEqual(account.currentBalanceMinor, 700_000)
    }

    func testCatchUpWithMultipleMissedMonths() throws {
        let calendar = Calendar.current
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "工商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "333333",
            openingBalanceMinor: 2_000_000, // 20,000 元
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        var startComp = DateComponents()
        startComp.year = 2026
        startComp.month = 5
        startComp.day = 1
        let startDate = calendar.date(from: startComp)!

        var nowComp = DateComponents()
        nowComp.year = 2026
        nowComp.month = 8
        nowComp.day = 20
        let now = calendar.date(from: nowComp)!

        // Monthly on 10th, 2000 元 (May 10, June 10, July 10, August 10 -> 4 times)
        let rule = RecurringRule(
            name: "每月定投",
            kind: .expense,
            amountMinor: 200_000,
            categoryName: "投资",
            accountName: "工商银行",
            accountID: account.id,
            frequency: .monthly,
            frequencyValue: 10,
            executionHour: 9,
            startDate: startDate,
            isAutoCommit: true,
            isEnabled: true,
            ledger: ledger
        )
        context.insert(rule)
        try context.save()

        let createdCount = try RecurringRuleEngine.catchUp(in: context, now: now)
        XCTAssertEqual(createdCount, 4, "应补齐 5/10, 6/10, 7/10, 8/10 共 4 笔流水")

        let entries = try context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt)]))
        XCTAssertEqual(entries.count, 4)

        // 20000 - 4 * 2000 = 12000 元 = 1_200_000
        let currentBalance = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
        XCTAssertEqual(currentBalance, 1_200_000)
    }
    private func manualFixture() throws -> (RecurringRule, Account, Date) {
        let ledger = Ledger(name: "手动账本", currencyCode: "CNY")
        let account = Account(name: "钱包", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "333333", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(ledger)
        context.insert(account)
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let now = cal.date(from: DateComponents(year: 2026, month: 3, day: 16))!
        let rule = RecurringRule(name: "房租", amountMinor: 1000, categoryName: "住房", accountName: account.name, accountID: account.id, frequency: .monthly, frequencyValue: 15, startDate: start, isAutoCommit: false, ledger: ledger)
        context.insert(rule)
        try context.save()
        return (rule, account, now)
    }

    func testManualCatchUpKeepsCursorAndBalanceUntilConfirmed() throws {
        let (rule, account, now) = try manualFixture()
        XCTAssertEqual(try RecurringRuleEngine.catchUp(in: context, now: now), 0)
        XCTAssertNil(rule.lastExecutedAt)
        XCTAssertEqual(account.currentBalanceMinor ?? account.openingBalanceMinor, 10_000)
        let pending = try XCTUnwrap(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first)
        XCTAssertEqual(pending.remainingCount, 3)
        let entry = try RecurringRuleEngine.confirm(pending, in: context, now: now)
        XCTAssertEqual(entry.occurredAt, pending.dueDate)
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first?.remainingCount, 2)
        XCTAssertThrowsError(try RecurringRuleEngine.confirm(pending, in: context, now: now))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
    }

    func testMissingUUIDDoesNotFallBackToSameNameAccount() throws {
        let (rule, account, now) = try manualFixture()
        rule.accountID = UUID()
        try context.save()
        let pending = try XCTUnwrap(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first)
        XCTAssertThrowsError(try RecurringRuleEngine.confirm(pending, in: context, now: now))
        XCTAssertNil(rule.lastExecutedAt)
        XCTAssertEqual(account.currentBalanceMinor ?? account.openingBalanceMinor, 10_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
    }

    func testSameNamedRulesHaveIndependentOccurrenceIDs() throws {
        let (first, account, now) = try manualFixture()
        let second = RecurringRule(name: first.name, amountMinor: first.amountMinor, categoryName: first.categoryName, accountName: account.name, accountID: account.id, frequency: .monthly, frequencyValue: 15, startDate: first.startDate, isAutoCommit: false, ledger: first.ledger)
        context.insert(second)
        try context.save()
        for rule in [first, second] {
            let pending = try XCTUnwrap(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first)
            _ = try RecurringRuleEngine.confirm(pending, in: context, now: now)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
        XCTAssertEqual(account.currentBalanceMinor, 8_000)
    }

    func testRuleCursorAndEntrySurvivePersistentRelaunch() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
        let configuration = ModelConfiguration(url: url)
        var firstContainer: ModelContainer? = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: configuration)
        var firstContext: ModelContext? = ModelContext(firstContainer!)
        let ledger = Ledger(name: "持久化账本", currencyCode: "CNY")
        let account = Account(name: "现金", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "333333", openingBalanceMinor: 10_000, ledger: ledger)
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 16))!
        let rule = RecurringRule(name: "房租", amountMinor: 1000, categoryName: "住房", accountName: account.name, accountID: account.id, frequency: .monthly, frequencyValue: 15, startDate: start, isAutoCommit: false, ledger: ledger)
        firstContext!.insert(ledger); firstContext!.insert(account); firstContext!.insert(rule)
        try firstContext!.save()
        let pending = try XCTUnwrap(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first)
        _ = try RecurringRuleEngine.confirm(pending, in: firstContext!, now: now)
        firstContext = nil; firstContainer = nil
        let reopened = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: configuration)
        let newContext = ModelContext(reopened)
        let rules = try newContext.fetch(FetchDescriptor<RecurringRule>())
        XCTAssertEqual(RecurringRuleEngine.pendingOccurrences(rules: rules, now: now).first?.remainingCount, 1)
        XCTAssertEqual(try newContext.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(try newContext.fetch(FetchDescriptor<Account>()).first?.currentBalanceMinor, 9_000)
    }

    func testAmountInputUsesMinorUnitsAndNormalizesChineseDecimalKeyboard() {
        XCTAssertEqual(RecurringRuleEngine.amountMinor(from: "12。34"), 1234)
        XCTAssertEqual(RecurringRuleEngine.amountMinor(from: "12．35"), 1235)
        XCTAssertNil(RecurringRuleEngine.amountMinor(from: "12元"))
        XCTAssertNil(RecurringRuleEngine.amountMinor(from: "-1"))
        XCTAssertNil(RecurringRuleEngine.amountMinor(from: "0"))
    }

    func testLegacyManualCursorRestoresUnwrittenDatesWithoutChargingOrReplayingDeletedEntries() throws {
        let (rule, account, now) = try manualFixture()
        let dates = RecurringRuleEngine.calculateDueDates(rule: rule, to: now)
        rule.lastExecutedAt = dates.last
        try context.save()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        try RecurringRuleEngine.repairLegacyManualCursors(rules: [rule], in: context, defaults: defaults)
        XCTAssertNil(rule.lastExecutedAt)
        XCTAssertEqual(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first?.remainingCount, 3)
        XCTAssertEqual(account.currentBalanceMinor ?? account.openingBalanceMinor, 10_000)
        let pending = try XCTUnwrap(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first)
        let entry = try RecurringRuleEngine.confirm(pending, in: context, now: now)
        try TransactionWriter.delete(entry, in: context)
        try RecurringRuleEngine.repairLegacyManualCursors(rules: [rule], in: context, defaults: defaults)
        XCTAssertEqual(rule.lastExecutedAt, dates.first)
        XCTAssertEqual(RecurringRuleEngine.pendingOccurrences(rules: [rule], now: now).first?.remainingCount, 2)
    }

}
