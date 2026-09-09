import XCTest
@testable import LedgerReplica

final class LedgerMathTests: XCTestCase {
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
    }
}

