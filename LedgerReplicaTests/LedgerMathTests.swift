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

        // 1. 测试加法：10 + 5 = 15
        "10".forEach { input.handle(String($0)) }
        input.handle("+")
        XCTAssertEqual(input.formulaDisplay, "10 +")
        "5".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "10 + 5")
        input.handle("=")
        XCTAssertEqual(input.amount, "15")
        XCTAssertEqual(input.resolvedAmountMinor(), 1_500)

        // 2. 测试 × ÷ 组合按键：第 1 次点击是 ×
        input.clearAll()
        "12.5".forEach { input.handle(String($0)) }
        input.handle("× ÷")
        XCTAssertEqual(input.formulaDisplay, "12.5 ×")
        "2".forEach { input.handle(String($0)) }
        XCTAssertEqual(input.formulaDisplay, "12.5 × 2")
        XCTAssertEqual(input.resolvedAmountMinor(), 2_500)
        XCTAssertEqual(input.amount, "25")

        // 3. 测试 × ÷ 组合按键切换：连续点击两次切为除法 ÷，100 ÷ 3
        input.clearAll()
        "100".forEach { input.handle(String($0)) }
        input.handle("× ÷") // 第一次是 ×
        XCTAssertEqual(input.formulaDisplay, "100 ×")
        input.handle("× ÷") // 连续点第二次切为 ÷
        XCTAssertEqual(input.formulaDisplay, "100 ÷")
        "3".forEach { input.handle(String($0)) }
        input.handle("=")
        XCTAssertEqual(input.amount, "33.33")
        XCTAssertEqual(input.resolvedAmountMinor(), 3_333)

        // 4. 测试负数直接录入：初始状态直接点 -，再点 3 -> 录入 -3
        input.clearAll()
        input.handle("-")
        XCTAssertEqual(input.amount, "-")
        input.handle("3")
        XCTAssertEqual(input.amount, "-3")
        XCTAssertEqual(input.resolvedAmountMinor(), -300)

        // 5. 测试正负号翻转 toggleSign
        input.toggleSign()
        XCTAssertEqual(input.amount, "3")
        XCTAssertEqual(input.resolvedAmountMinor(), 300)
        input.toggleSign()
        XCTAssertEqual(input.amount, "-3")
        XCTAssertEqual(input.resolvedAmountMinor(), -300)

        // 6. 测试负数运算结果保留：5 - 8 = -3
        input.clearAll()
        input.handle("5")
        input.handle("-")
        input.handle("8")
        input.handle("=")
        XCTAssertEqual(input.amount, "-3")
        XCTAssertEqual(input.resolvedAmountMinor(), -300)

        // 7. 测试退格撤销与全量清空
        input.clearAll()
        "88".forEach { input.handle(String($0)) }
        input.handle("-")
        XCTAssertEqual(input.formulaDisplay, "88 -")
        input.handle("delete")
        XCTAssertEqual(input.formulaDisplay, "")
        XCTAssertEqual(input.amount, "88")

        input.clearAll()
        XCTAssertEqual(input.amount, "0")
        XCTAssertEqual(input.formulaDisplay, "")
    }
}

