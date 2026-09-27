import Foundation
import SwiftData

enum RecurringFrequencyType: String, Codable, CaseIterable, Sendable {
    case daily = "daily"
    case weekly = "weekly"
    case monthly = "monthly"
    case yearly = "yearly"

    var title: String {
        switch self {
        case .daily: "每天"
        case .weekly: "每周"
        case .monthly: "每月"
        case .yearly: "每年"
        }
    }
}

@Model
final class RecurringRule {
    @Attribute(.unique) var id: UUID
    var name: String
    var kindRaw: String
    var amountMinor: Int64
    var currencyCode: String
    var categoryName: String
    var categorySourceIdentifier: String?
    var accountName: String
    var accountID: UUID?
    var destinationAccountName: String?
    var destinationAccountID: UUID?
    var note: String
    var frequencyRaw: String
    var frequencyValue: Int
    var frequencySecondaryValue: Int
    var executionHour: Int
    var executionMinute: Int
    var startDate: Date
    var endDate: Date?
    var lastExecutedAt: Date?
    var isAutoCommit: Bool
    var isEnabled: Bool
    var notificationEnabled: Bool
    var createdAt: Date
    var updatedAt: Date
    var ledger: Ledger?

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var frequency: RecurringFrequencyType {
        get { RecurringFrequencyType(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        name: String,
        kind: EntryKind = .expense,
        amountMinor: Int64,
        currencyCode: String = "CNY",
        categoryName: String,
        categorySourceIdentifier: String? = nil,
        accountName: String,
        accountID: UUID? = nil,
        destinationAccountName: String? = nil,
        destinationAccountID: UUID? = nil,
        note: String = "",
        frequency: RecurringFrequencyType = .monthly,
        frequencyValue: Int = 15,
        frequencySecondaryValue: Int = 1,
        executionHour: Int = 9,
        executionMinute: Int = 0,
        startDate: Date = .now,
        endDate: Date? = nil,
        lastExecutedAt: Date? = nil,
        isAutoCommit: Bool = true,
        isEnabled: Bool = true,
        notificationEnabled: Bool = true,
        ledger: Ledger? = nil
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.amountMinor = amountMinor
        self.currencyCode = currencyCode
        self.categoryName = categoryName
        self.categorySourceIdentifier = categorySourceIdentifier
        self.accountName = accountName
        self.accountID = accountID
        self.destinationAccountName = destinationAccountName
        self.destinationAccountID = destinationAccountID
        self.note = note
        self.frequencyRaw = frequency.rawValue
        self.frequencyValue = frequencyValue
        self.frequencySecondaryValue = frequencySecondaryValue
        self.executionHour = executionHour
        self.executionMinute = executionMinute
        self.startDate = startDate
        self.endDate = endDate
        self.lastExecutedAt = lastExecutedAt
        self.isAutoCommit = isAutoCommit
        self.isEnabled = isEnabled
        self.notificationEnabled = notificationEnabled
        self.createdAt = .now
        self.updatedAt = .now
        self.ledger = ledger
    }

    var frequencyDescription: String {
        switch frequency {
        case .monthly:
            return "每月 \(frequencyValue) 日 \(String(format: "%02d:%02d", executionHour, executionMinute))"
        case .weekly:
            let weekdayNames = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let name = (frequencyValue >= 1 && frequencyValue <= 7) ? weekdayNames[frequencyValue] : "周一"
            return "每\(name) \(String(format: "%02d:%02d", executionHour, executionMinute))"
        case .daily:
            if frequencyValue <= 1 {
                return "每天 \(String(format: "%02d:%02d", executionHour, executionMinute))"
            } else {
                return "每隔 \(frequencyValue) 天 \(String(format: "%02d:%02d", executionHour, executionMinute))"
            }
        case .yearly:
            return "每年 \(frequencyValue)月\(frequencySecondaryValue)日 \(String(format: "%02d:%02d", executionHour, executionMinute))"
        }
    }

    func formattedEntryNote() -> String {
        let tag = "[周期记账]"
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "\(tag) \(name)"
        }
        return "\(trimmed)（\(tag) \(name)）"
    }
}
