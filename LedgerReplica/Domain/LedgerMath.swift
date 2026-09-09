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
        let interval = calendar.dateInterval(of: .month, for: date)
        let confirmed = entries.filter { entry in
            guard entry.status == .confirmed else { return false }
            guard let interval else { return false }
            return interval.contains(entry.occurredAt)
        }

        let expense = confirmed
            .filter { $0.kind == .expense }
            .reduce(into: Int64.zero) { $0 += $1.amountMinor }
        let income = confirmed
            .filter { $0.kind == .income || $0.kind == .refund }
            .reduce(into: Int64.zero) { $0 += $1.amountMinor }

        return LedgerMonthSummary(expenseMinor: expense, incomeMinor: income)
    }

    static func daySummary(entries: [LedgerEntry]) -> LedgerMonthSummary {
        let confirmed = entries.filter { $0.status == .confirmed }
        let expense = confirmed
            .filter { $0.kind == .expense }
            .reduce(into: Int64.zero) { $0 += $1.amountMinor }
        let income = confirmed
            .filter { $0.kind == .income || $0.kind == .refund }
            .reduce(into: Int64.zero) { $0 += $1.amountMinor }
        return LedgerMonthSummary(expenseMinor: expense, incomeMinor: income)
    }
}

enum MoneyValue {
    private static let cnyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "CNY"
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func minorUnits(from input: String, allowsNegative: Bool = false) -> Int64? {
        let normalized = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard !normalized.isEmpty,
              let decimal = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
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
        let formatter: NumberFormatter
        if currencyCode == "CNY" {
            formatter = cnyFormatter
        } else {
            formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = currencyCode
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        }
        let value = NSDecimalNumber(value: minorUnits).dividing(by: 100)
        return formatter.string(from: value) ?? "¥0.00"
    }

    static func decimalString(_ minorUnits: Int64) -> String {
        let sign = minorUnits < 0 ? "-" : ""
        let absolute = minorUnits.magnitude
        return "\(sign)\(absolute / 100).\(String(format: "%02llu", absolute % 100))"
    }
}
