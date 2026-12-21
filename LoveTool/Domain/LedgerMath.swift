import Foundation

struct LedgerMonthSummary: Equatable {
    let expenseMinor: Int64
    let incomeMinor: Int64

    var balanceMinor: Int64 { incomeMinor - expenseMinor }
}

enum LedgerMath {
    static func balanceMinor(
        for account: Account,
        postings: [Posting]? = nil
    ) -> Int64 {
        let source = postings ?? account.postings
        return account.openingBalanceMinor + source.reduce(into: Int64.zero) { result, posting in
            guard posting.entry?.status != .voided else { return }
            result += posting.amountMinor
        }
    }

    static func monthSummary(
        entries: [LedgerEntry],
        containing date: Date,
        calendar: Calendar = .current
    ) -> LedgerMonthSummary {
        guard let interval = calendar.dateInterval(of: .month, for: date) else {
            return LedgerSummaryTotals().summary
        }
        var totals = LedgerSummaryTotals()
        for entry in entries where interval.contains(entry.occurredAt) {
            totals.include(entry)
        }
        return totals.summary
    }

    static func daySummary(entries: [LedgerEntry]) -> LedgerMonthSummary {
        var totals = LedgerSummaryTotals()
        for entry in entries { totals.include(entry) }
        return totals.summary
    }
}

struct LedgerSummaryTotals {
    private var expenseMinor: Int64 = 0
    private var incomeMinor: Int64 = 0

    var summary: LedgerMonthSummary {
        LedgerMonthSummary(expenseMinor: expenseMinor, incomeMinor: incomeMinor)
    }

    mutating func include(_ entry: LedgerEntry) {
        guard entry.status == .confirmed else { return }
        switch entry.kind {
        case .expense: expenseMinor += entry.amountMinor
        case .income: incomeMinor += entry.amountMinor
        case .refund: expenseMinor -= entry.amountMinor
        case .transfer, .adjustment: break
        }
    }

    mutating func add(_ subtotal: LedgerMonthSummary) {
        expenseMinor += subtotal.expenseMinor
        incomeMinor += subtotal.incomeMinor
    }

}

enum MoneyValue {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let cnyFormatter = makeFormatter(currencyCode: "CNY")
    private static let formatterLock = NSLock()
    private static var formatters: [String: NumberFormatter] = [:]

    static func minorUnits(from input: String, allowsNegative: Bool = false) -> Int64? {
        let normalized = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard !normalized.isEmpty,
              let decimal = Decimal(string: normalized, locale: posixLocale),
              allowsNegative || decimal >= 0 else {
            return nil
        }

        var source = decimal
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 2, .plain)
        let number = NSDecimalNumber(decimal: rounded * 100)
        guard number != .notANumber else { return nil }
        return number.int64Value
    }

    static func formatted(_ minorUnits: Int64, currencyCode: String = "CNY") -> String {
        let value = NSDecimalNumber(value: minorUnits).dividing(by: 100)
        if currencyCode == "CNY" {
            return cnyFormatter.string(from: value) ?? "¥0.00"
        }
        return formatterLock.withLock {
            let formatter: NumberFormatter
            if let cached = formatters[currencyCode] {
                formatter = cached
            } else {
                formatter = makeFormatter(currencyCode: currencyCode)
                formatters[currencyCode] = formatter
            }
            return formatter.string(from: value) ?? "¥0.00"
        }
    }

    private static func makeFormatter(currencyCode: String) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }

    static func decimalString(_ minorUnits: Int64) -> String {
        let sign = minorUnits < 0 ? "-" : ""
        let absolute = minorUnits.magnitude
        return "\(sign)\(absolute / 100).\(String(format: "%02llu", absolute % 100))"
    }
}
