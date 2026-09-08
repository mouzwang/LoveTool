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
}
