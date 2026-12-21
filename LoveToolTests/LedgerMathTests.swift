import XCTest
@testable import LoveTool

final class LedgerMathTests: XCTestCase {
    func testAccountGroupStoreCachesAndPersistsCustomDefaults() {
        let suiteName = "AccountGroupStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accountID = UUID()

        XCTAssertNil(AccountGroupStore.rawValue(for: accountID, defaults: defaults))
        AccountGroupStore.set(AccountGroup.credit.rawValue, for: accountID, defaults: defaults)
        XCTAssertEqual(AccountGroupStore.rawValue(for: accountID, defaults: defaults), AccountGroup.credit.rawValue)

        AccountGroupStore.set(nil, for: accountID, defaults: defaults)
        XCTAssertNil(AccountGroupStore.rawValue(for: accountID, defaults: defaults))
    }

    func testAccountGroupingPerformsSinglePassGrouping() {
        let cash = Account(name: "现金", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "FFFFFF")
        let credit = Account(name: "花呗", kind: .creditCard, typeName: "信用", systemSymbol: "creditcard", colorHex: "FFFFFF")
        defer {
            AccountGroupStore.set(nil, for: cash.id)
            AccountGroupStore.set(nil, for: credit.id)
            AccountGroupStore.invalidateCache()
        }
        cash.group = .funds
        credit.group = .credit

        let grouped = AccountGrouping.group([cash, credit])

        XCTAssertEqual(grouped[.funds]?.map(\.id), [cash.id])
        XCTAssertEqual(grouped[.credit]?.map(\.id), [credit.id])
    }

    func testLedgerMonthProjectionSortsDaysAndFlattensEveryEntry() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let newest = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 22, hour: 18)))
        let olderSameDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 22, hour: 8)))
        let previousDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 21, hour: 23)))
        let entries = [
            LedgerEntry(kind: .expense, amountMinor: 100, occurredAt: olderSameDay),
            LedgerEntry(kind: .income, amountMinor: 500, occurredAt: previousDay),
            LedgerEntry(kind: .expense, amountMinor: 200, occurredAt: newest)
        ]

        let projection = LedgerMonthProjection(entries: entries, calendar: calendar)

        XCTAssertEqual(projection.dayGroups.count, 2)
        XCTAssertEqual(projection.dayGroups[0].entries.map(\.occurredAt), [newest, olderSameDay])
        XCTAssertEqual(projection.dayGroups[1].entries.map(\.occurredAt), [previousDay])
        XCTAssertEqual(projection.items.count, entries.count + projection.dayGroups.count * 2)
        XCTAssertEqual(Set(projection.items.compactMap { item -> UUID? in
            guard case .entry(let entry, _) = item else { return nil }
            return entry.id
        }), Set(entries.map(\.id)))
    }

    func testMoneyParserUsesMinorUnitsWithoutFloatingPointDrift() {
        XCTAssertEqual(MoneyValue.minorUnits(from: "0.10"), 10)
        XCTAssertEqual(MoneyValue.minorUnits(from: "12.345"), 1_235)
        XCTAssertEqual(MoneyValue.minorUnits(from: "1,234.56"), 123_456)
        XCTAssertNil(MoneyValue.minorUnits(from: "not-money"))
    }

    func testAccountBalanceIncludesOpeningBalanceAndConfirmedPostings() {
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(
            name: "储蓄卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "building.columns",
            colorHex: "4C7DF0",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        let expense = LedgerEntry(kind: .expense, amountMinor: 1_500, ledger: ledger)
        let income = LedgerEntry(kind: .income, amountMinor: 2_000, ledger: ledger)
        let voided = LedgerEntry(kind: .expense, status: .voided, amountMinor: 9_999, ledger: ledger)
        let postings = [
            Posting(amountMinor: -1_500, account: account, entry: expense),
            Posting(amountMinor: 2_000, account: account, entry: income),
            Posting(amountMinor: -9_999, account: account, entry: voided)
        ]

        XCTAssertEqual(LedgerMath.balanceMinor(for: account, postings: postings), 10_500)
    }

    func testTransferChangesAccountsButPreservesCombinedBalance() {
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let source = Account(
            name: "银行卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "building.columns",
            colorHex: "4C7DF0",
            openingBalanceMinor: 20_000,
            ledger: ledger
        )
        let destination = Account(
            name: "现金",
            kind: .cash,
            typeName: "现金钱包",
            systemSymbol: "wallet.pass",
            colorHex: "F6B51F",
            openingBalanceMinor: 3_000,
            ledger: ledger
        )
        let transfer = LedgerEntry(kind: .transfer, amountMinor: 5_000, ledger: ledger)
        let sourcePosting = Posting(amountMinor: -5_000, account: source, entry: transfer)
        let destinationPosting = Posting(amountMinor: 5_000, account: destination, entry: transfer)

        let before = source.openingBalanceMinor + destination.openingBalanceMinor
        let after = LedgerMath.balanceMinor(for: source, postings: [sourcePosting])
            + LedgerMath.balanceMinor(for: destination, postings: [destinationPosting])

        XCTAssertEqual(after, before)
    }

    func testMonthlySummaryExcludesTransfersAndVoidedEntries() {
        let calendar = Calendar(identifier: .gregorian)
        let date = DateComponents(calendar: calendar, year: 2026, month: 8, day: 10).date!
        let entries = [
            LedgerEntry(kind: .expense, amountMinor: 1_000, occurredAt: date),
            LedgerEntry(kind: .income, amountMinor: 4_000, occurredAt: date),
            LedgerEntry(kind: .transfer, amountMinor: 2_000, occurredAt: date),
            LedgerEntry(kind: .expense, status: .voided, amountMinor: 9_999, occurredAt: date)
        ]

        let summary = LedgerMath.monthSummary(entries: entries, containing: date, calendar: calendar)

        XCTAssertEqual(summary.expenseMinor, 1_000)
        XCTAssertEqual(summary.incomeMinor, 4_000)
        XCTAssertEqual(summary.balanceMinor, 3_000)
    }

    func testDaySummaryExcludesTransfersAndVoidedEntries() {
        let entries = [
            LedgerEntry(kind: .expense, amountMinor: 1_200),
            LedgerEntry(kind: .income, amountMinor: 4_500),
            LedgerEntry(kind: .transfer, amountMinor: 800),
            LedgerEntry(kind: .expense, status: .voided, amountMinor: 9_999)
        ]

        XCTAssertEqual(
            LedgerMath.daySummary(entries: entries),
            LedgerMonthSummary(expenseMinor: 1_200, incomeMinor: 4_500)
        )
    }

    func testRefundOffsetsExpenseIncludingNegativeCrossMonthNetExpense() {
        let calendar = Calendar(identifier: .gregorian)
        let date = DateComponents(calendar: calendar, year: 2026, month: 9, day: 15).date!
        // Partial refund offsets same-month expense without inflating income.
        let partialEntries = [
            LedgerEntry(kind: .expense, amountMinor: 10_000, occurredAt: date),
            LedgerEntry(kind: .refund, amountMinor: 3_500, occurredAt: date),
            LedgerEntry(kind: .income, amountMinor: 20_000, occurredAt: date)
        ]
        let partial = LedgerMath.monthSummary(entries: partialEntries, containing: date, calendar: calendar)
        XCTAssertEqual(partial.expenseMinor, 6_500)
        XCTAssertEqual(partial.incomeMinor, 20_000)
        XCTAssertEqual(partial.balanceMinor, 13_500)

        // Cross-month refund larger than current month expense yields negative net expense.
        let negativeEntries = [
            LedgerEntry(kind: .expense, amountMinor: 2_000, occurredAt: date),
            LedgerEntry(kind: .refund, amountMinor: 5_000, occurredAt: date),
            LedgerEntry(kind: .income, amountMinor: 1_000, occurredAt: date)
        ]
        let negative = LedgerMath.monthSummary(entries: negativeEntries, containing: date, calendar: calendar)
        XCTAssertEqual(negative.expenseMinor, -3_000)
        XCTAssertEqual(negative.incomeMinor, 1_000)
        XCTAssertEqual(negative.balanceMinor, 4_000)
    }

    func testAccountGroupRecommendationGenericDictionary() {
        XCTAssertEqual(AccountGroup.recommended(name: "某房贷储蓄卡"), .funds)
        XCTAssertEqual(AccountGroup.recommended(name: "某借记卡"), .funds)
        XCTAssertEqual(AccountGroup.recommended(name: "家庭房贷"), .payable)
        XCTAssertEqual(AccountGroup.recommended(name: "某平台贷款"), .credit)
        XCTAssertEqual(AccountGroup.recommended(name: "某花呗"), .credit)
        XCTAssertEqual(AccountGroup.recommended(name: "某月付"), .credit)
        XCTAssertEqual(AccountGroup.recommended(name: "某白条"), .credit)
        XCTAssertEqual(AccountGroup.recommended(name: "某保险"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某人寿"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某重疾"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某养老金"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某公积金"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某基金"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某股票"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某定期"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某理财"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某网商"), .investment)
        XCTAssertEqual(AccountGroup.recommended(name: "某投资"), .investment)
    }

    func testDecimalStringRoundTripsMinorUnits() {
        XCTAssertEqual(MoneyValue.decimalString(0), "0.00")
        XCTAssertEqual(MoneyValue.decimalString(1_235), "12.35")
        XCTAssertEqual(MoneyValue.decimalString(-5), "-0.05")
    }

    func testArithmeticOperations() {
        XCTAssertEqual(ArithmeticOperation.add.apply(Decimal(10), Decimal(5)), Decimal(15))
        XCTAssertEqual(ArithmeticOperation.subtract.apply(Decimal(20), Decimal(5.5)), Decimal(14.5))
        XCTAssertEqual(ArithmeticOperation.multiply.apply(Decimal(12.5), Decimal(2)), Decimal(25))
        XCTAssertEqual(ArithmeticOperation.divide.apply(Decimal(100), Decimal(4)), Decimal(25))
        XCTAssertNil(ArithmeticOperation.divide.apply(Decimal(100), Decimal(0)))
    }

    func testTransactionAmountInputArithmeticAndAutoResolve() {
        let input = TransactionAmountInput(amount: "")

        // 1. 测试加法与实时汇总：3 + 3 + 3，输入第二个 3 时主结果显示 6，上方显示 3 + 3；输入第三个 3 时主结果显示 9，上方显示 3 + 3 + 3
        "3".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.amount, "3")
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertFalse(input.isCalculating) // 未按运算符时不展示上方灰色公式行

        input.handle("+")
        XCTAssertTrue(input.isCalculating)
        XCTAssertEqual(input.formulaDisplay, "3 +")
        XCTAssertEqual(input.amount, "3")

        "3".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "3 + 3") // 上方一直完整显示公式，不提前折算
        XCTAssertEqual(input.amount, "6") // 主金额处实时汇总为 6

        input.handle("+")
        XCTAssertEqual(input.formulaDisplay, "3 + 3 +")
        XCTAssertEqual(input.amount, "6")

        "3".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "3 + 3 + 3")
        XCTAssertEqual(input.amount, "9") // 主金额处实时汇总为 9

        input.handle("=")
        XCTAssertFalse(input.isCalculating)
        XCTAssertEqual(input.formulaDisplay, "") // 点击等号后公式清空收起
        XCTAssertEqual(input.amount, "9")
        XCTAssertEqual(input.resolvedAmountMinor(), 900)

        // 2. 测试多笔运算保留完整轨迹、乘除优先于加减、主结果实时汇总：10 + 5 × 2 = 20
        input.clearAll()
        "10".forEach { input.handle(String($0)) }
        input.handle("+")
        "5".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "10 + 5")
        XCTAssertEqual(input.amount, "15")
        // 点击乘号，此时不会提前把 10+5 算成 15，而是完整保留公式 10 + 5 ×
        input.handle("× ÷")
        XCTAssertEqual(input.formulaDisplay, "10 + 5 ×")
        XCTAssertEqual(input.amount, "15")
        "2".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "10 + 5 × 2")
        XCTAssertEqual(input.amount, "20") // 遵循优先级 10 + 10 = 20
        XCTAssertTrue(input.isCalculating)
        input.handle("=")
        XCTAssertFalse(input.isCalculating)
        XCTAssertEqual(input.amount, "20")
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertEqual(input.resolvedAmountMinor(), 2_000)

        // 3. 测试长表达式多操作符优先级与实时汇总：100 - 20 ÷ 4 + 3 × 5 = 110 (100 - 5 + 15 = 110)
        input.clearAll()
        "100".forEach { input.handle(String($0)) }
        input.handle("-")
        "20".forEach { input.handle(String($0)) }
        input.handle("× ÷") // ×
        input.handle("× ÷") // 切换为 ÷
        "4".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.amount, "95") // 100 - 5 = 95
        input.handle("+")
        "3".forEach { input.handle(String($0)) }
        input.handle("× ÷") // ×
        "5".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "100 - 20 ÷ 4 + 3 × 5")
        XCTAssertEqual(input.amount, "110") // 95 + 15 = 110
        input.handle("=")
        XCTAssertEqual(input.amount, "110")
        XCTAssertEqual(input.formulaDisplay, "")

        // 4. 测试 × ÷ 连续点击切换：100 ÷ 3 = 33.33
        input.clearAll()
        "100".forEach { input.handle(String($0)) }
        input.handle("× ÷") // 第一次是 ×
        XCTAssertEqual(input.formulaDisplay, "100 ×")
        input.handle("× ÷") // 连续点第二次切为 ÷
        XCTAssertEqual(input.formulaDisplay, "100 ÷")
        "3".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.amount, "33.33")
        input.handle("=")
        XCTAssertEqual(input.amount, "33.33")
        XCTAssertEqual(input.resolvedAmountMinor(), 3_333)

        // 5. 测试操作符连续输入直接替换：10 + 误按 -> 点击 - 自动替换为 10 -
        input.clearAll()
        "10".forEach { input.handle(String($0)) }
        input.handle("+")
        XCTAssertEqual(input.formulaDisplay, "10 +")
        input.handle("-")
        XCTAssertEqual(input.formulaDisplay, "10 -")
        "4".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.amount, "6")
        input.handle("=")
        XCTAssertEqual(input.amount, "6")

        // 6. 测试负数直接录入：初始状态直接点 -，再点 3 -> 录入 -3
        input.clearAll()
        input.handle("-")
        XCTAssertEqual(input.amount, "-")
        XCTAssertFalse(input.isCalculating)
        XCTAssertEqual(input.formulaDisplay, "") // 录入负数非计算，不显示公式
        input.handle("3")
        XCTAssertEqual(input.amount, "-3")
        XCTAssertEqual(input.resolvedAmountMinor(), -300)

        // 7. 测试负数参与运算：-3 + 5 = 2
        input.handle("+")
        XCTAssertTrue(input.isCalculating)
        XCTAssertEqual(input.formulaDisplay, "-3 +")
        "5".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.amount, "2")
        input.handle("=")
        XCTAssertEqual(input.amount, "2")
        XCTAssertEqual(input.resolvedAmountMinor(), 200)

        // 8. 测试正负号翻转 toggleSign
        input.clearAll()
        "5".forEach { input.handle(String($0)) }
        input.toggleSign()
        XCTAssertEqual(input.amount, "-5")
        XCTAssertEqual(input.resolvedAmountMinor(), -500)
        input.toggleSign()
        XCTAssertEqual(input.amount, "5")
        XCTAssertEqual(input.resolvedAmountMinor(), 500)

        // 9. 测试算式中退格撤销（逐字符退格、撤销运算符并恢复上一数字）
        input.clearAll()
        "12".forEach { input.handle(String($0)) }
        input.handle("+")
        "34".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "12 + 34")
        XCTAssertEqual(input.amount, "46")
        input.handle("delete") // 删掉 '4'
        XCTAssertEqual(input.formulaDisplay, "12 + 3")
        XCTAssertEqual(input.amount, "15")
        input.handle("delete") // 删掉 '3'
        XCTAssertEqual(input.formulaDisplay, "12 +")
        XCTAssertEqual(input.amount, "12")
        input.handle("delete") // 删掉 '+' 运算符，恢复 '12' 到 amount
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertFalse(input.isCalculating) // 恢复到未计算状态，公式行隐藏
        XCTAssertEqual(input.amount, "12")
        input.handle("delete") // 删掉 '2'
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertEqual(input.amount, "1")

        // 10. 测试长按退格/全量清空
        input.clearAll()
        XCTAssertEqual(input.amount, "0")
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertFalse(input.isCalculating)

        // 11. 测试编辑模式初始覆盖与一键清空
        let editInput = TransactionAmountInput(amount: "35.50", isInitialEdit: true)
        XCTAssertTrue(editInput.isInitialEditState)
        XCTAssertEqual(editInput.amount, "35.50")

        // 11.1 首个按键为数字时，立即覆盖原有金额
        editInput.handle("4")
        XCTAssertFalse(editInput.isInitialEditState)
        XCTAssertEqual(editInput.amount, "4")
        editInput.handle("0")
        XCTAssertEqual(editInput.amount, "40")
        XCTAssertEqual(editInput.resolvedAmountMinor(), 4_000)

        // 11.2 首个按键为删除时，直接单次点击清空全部原有金额
        let deleteInput = TransactionAmountInput(amount: "128.00", isInitialEdit: true)
        XCTAssertTrue(deleteInput.isInitialEditState)
        deleteInput.handle("delete")
        XCTAssertFalse(deleteInput.isInitialEditState)
        XCTAssertEqual(deleteInput.amount, "0")
        XCTAssertEqual(deleteInput.resolvedAmountMinor(), 0)

        // 11.3 首个按键为运算符时，保留原有金额作为第一操作数进入算式
        let opInput = TransactionAmountInput(amount: "50", isInitialEdit: true)
        XCTAssertTrue(opInput.isInitialEditState)
        opInput.handle("+")
        XCTAssertFalse(opInput.isInitialEditState)
        XCTAssertEqual(opInput.formulaDisplay, "50 +")
        "10".forEach { opInput.handle(String($0)) }
        XCTAssertEqual(opInput.amount, "60")
        XCTAssertEqual(opInput.resolvedAmountMinor(), 6_000)

        // 12. 测试金额为 0 的流水支持解析
        let zeroInput = TransactionAmountInput(amount: "0")
        XCTAssertEqual(zeroInput.resolvedAmountMinor(), 0)
        let zeroPointInput = TransactionAmountInput(amount: "0.00")
        XCTAssertEqual(zeroPointInput.resolvedAmountMinor(), 0)
    }
}
