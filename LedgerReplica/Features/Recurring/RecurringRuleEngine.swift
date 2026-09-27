import Foundation
import SwiftData
import UserNotifications

@MainActor
enum RecurringNotificationScheduler {
    static func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                return false
            }
        }
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    static func scheduleNotification(for rule: RecurringRule) {
        guard rule.isEnabled && rule.notificationEnabled else {
            removeNotification(for: rule)
            return
        }

        let center = UNUserNotificationCenter.current()
        let identifier = "recurring_rule_\(rule.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        let content = UNMutableNotificationContent()
        content.title = "周期记账提醒"
        let sign = rule.kind == .expense ? "-" : "+"
        let amountText = "\(sign)\(Decimal(rule.amountMinor) / 100) 元"
        content.body = "【\(rule.name)】\(amountText) 已按计划记入（\(rule.accountName)）"
        content.sound = .default
        content.userInfo = ["ruleID": rule.id.uuidString]

        var dateComponents = DateComponents()
        dateComponents.hour = rule.executionHour
        dateComponents.minute = rule.executionMinute

        switch rule.frequency {
        case .monthly:
            dateComponents.day = rule.frequencyValue
        case .weekly:
            dateComponents.weekday = rule.frequencyValue
        case .daily:
            break
        case .yearly:
            dateComponents.month = rule.frequencyValue
            dateComponents.day = rule.frequencySecondaryValue
        }

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
    }

    static func removeNotification(for rule: RecurringRule) {
        let identifier = "recurring_rule_\(rule.id.uuidString)"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}

final class RecurringRuleEngine {
    static func calculateDueDates(
        rule: RecurringRule,
        from fromDateParam: Date? = nil,
        to toDate: Date,
        calendar: Calendar = .current
    ) -> [Date] {
        let baseFrom = fromDateParam ?? rule.lastExecutedAt ?? rule.startDate
        guard baseFrom < toDate else { return [] }

        var results: [Date] = []

        switch rule.frequency {
        case .monthly:
            var currentComponents = calendar.dateComponents([.year, .month], from: baseFrom)
            let endComponents = calendar.dateComponents([.year, .month], from: toDate)

            while true {
                guard let monthBaseDate = calendar.date(from: currentComponents) else { break }
                let daysInMonth = calendar.range(of: .day, in: .month, for: monthBaseDate)?.count ?? 30
                var candidateComponents = currentComponents
                candidateComponents.day = min(rule.frequencyValue, daysInMonth)
                candidateComponents.hour = rule.executionHour
                candidateComponents.minute = rule.executionMinute
                candidateComponents.second = 0

                if let candidate = calendar.date(from: candidateComponents) {
                    if candidate > baseFrom && candidate <= toDate && candidate >= rule.startDate {
                        if let end = rule.endDate, candidate > end {
                            // Exceeded end date
                        } else if let last = rule.lastExecutedAt, candidate <= last {
                            // Already executed
                        } else {
                            results.append(candidate)
                        }
                    }
                }

                if currentComponents.year == endComponents.year && currentComponents.month == endComponents.month {
                    break
                }
                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthBaseDate) else { break }
                currentComponents = calendar.dateComponents([.year, .month], from: nextMonth)
                if results.count >= 120 { break }
            }

        case .weekly:
            var matchingComp = DateComponents()
            matchingComp.weekday = rule.frequencyValue
            matchingComp.hour = rule.executionHour
            matchingComp.minute = rule.executionMinute
            matchingComp.second = 0

            var cursor = baseFrom
            while let next = calendar.nextDate(after: cursor, matching: matchingComp, matchingPolicy: .nextTime), next <= toDate {
                if next >= rule.startDate {
                    if let end = rule.endDate, next > end {
                        break
                    } else if let last = rule.lastExecutedAt, next <= last {
                        // Already executed
                    } else {
                        results.append(next)
                    }
                }
                cursor = next
                if results.count >= 120 { break }
            }

        case .daily:
            let interval = max(1, rule.frequencyValue)
            var cursor = calendar.date(bySettingHour: rule.executionHour, minute: rule.executionMinute, second: 0, of: baseFrom) ?? baseFrom
            if cursor <= baseFrom {
                cursor = calendar.date(byAdding: .day, value: interval, to: cursor) ?? cursor
            }
            while cursor <= toDate {
                if cursor >= rule.startDate {
                    if let end = rule.endDate, cursor > end {
                        break
                    } else if let last = rule.lastExecutedAt, cursor <= last {
                        // Already executed
                    } else {
                        results.append(cursor)
                    }
                }
                cursor = calendar.date(byAdding: .day, value: interval, to: cursor) ?? cursor
                if results.count >= 120 { break }
            }

        case .yearly:
            var matchingComp = DateComponents()
            matchingComp.month = rule.frequencyValue
            matchingComp.day = rule.frequencySecondaryValue
            matchingComp.hour = rule.executionHour
            matchingComp.minute = rule.executionMinute
            matchingComp.second = 0

            var cursor = baseFrom
            while let next = calendar.nextDate(after: cursor, matching: matchingComp, matchingPolicy: .nextTime), next <= toDate {
                if next >= rule.startDate {
                    if let end = rule.endDate, next > end {
                        break
                    } else if let last = rule.lastExecutedAt, next <= last {
                        // Already executed
                    } else {
                        results.append(next)
                    }
                }
                cursor = next
                if results.count >= 50 { break }
            }
        }

        return results
    }

    static func nextDueDate(for rule: RecurringRule, from referenceDate: Date = .now, calendar: Calendar = .current) -> Date? {
        guard rule.isEnabled else { return nil }

        let baseDate = max(rule.startDate, referenceDate)
        var nextCandidate: Date?

        switch rule.frequency {
        case .monthly:
            var currentComponents = calendar.dateComponents([.year, .month], from: baseDate)
            for _ in 0..<12 {
                guard let monthBaseDate = calendar.date(from: currentComponents) else { break }
                let daysInMonth = calendar.range(of: .day, in: .month, for: monthBaseDate)?.count ?? 30
                var comp = currentComponents
                comp.day = min(rule.frequencyValue, daysInMonth)
                comp.hour = rule.executionHour
                comp.minute = rule.executionMinute
                comp.second = 0
                if let candidate = calendar.date(from: comp), candidate > referenceDate {
                    nextCandidate = candidate
                    break
                }
                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthBaseDate) else { break }
                currentComponents = calendar.dateComponents([.year, .month], from: nextMonth)
            }

        case .weekly:
            var comp = DateComponents()
            comp.weekday = rule.frequencyValue
            comp.hour = rule.executionHour
            comp.minute = rule.executionMinute
            comp.second = 0
            nextCandidate = calendar.nextDate(after: baseDate, matching: comp, matchingPolicy: .nextTime)

        case .daily:
            var comp = calendar.date(bySettingHour: rule.executionHour, minute: rule.executionMinute, second: 0, of: baseDate) ?? baseDate
            if comp <= baseDate {
                comp = calendar.date(byAdding: .day, value: max(1, rule.frequencyValue), to: comp) ?? comp
            }
            nextCandidate = comp

        case .yearly:
            var comp = DateComponents()
            comp.month = rule.frequencyValue
            comp.day = rule.frequencySecondaryValue
            comp.hour = rule.executionHour
            comp.minute = rule.executionMinute
            comp.second = 0
            nextCandidate = calendar.nextDate(after: baseDate, matching: comp, matchingPolicy: .nextTime)
        }

        if let nextCandidate, let end = rule.endDate, nextCandidate > end {
            return nil
        }
        return nextCandidate
    }

    @discardableResult
    static func catchUp(in context: ModelContext, now: Date = .now) throws -> Int {
        let descriptor = FetchDescriptor<RecurringRule>()
        let rules = (try? context.fetch(descriptor)) ?? []
        let activeRules = rules.filter { $0.isEnabled }

        guard !activeRules.isEmpty else { return 0 }

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        var totalCreated = 0

        for rule in activeRules {
            let dueDates = calculateDueDates(rule: rule, to: now)
            guard !dueDates.isEmpty else { continue }

            guard let sourceAccount = accounts.first(where: {
                if let id = rule.accountID, $0.id == id { return true }
                return $0.name == rule.accountName
            }) else {
                continue
            }

            var destAccount: Account? = nil
            if rule.kind == .transfer, let destName = rule.destinationAccountName {
                destAccount = accounts.first(where: {
                    if let id = rule.destinationAccountID, $0.id == id { return true }
                    return $0.name == destName
                })
            }

            for dueDate in dueDates {
                let note = rule.formattedEntryNote()
                let calendar = Calendar.current
                let startOfDay = calendar.startOfDay(for: dueDate)
                let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? dueDate
                let targetAmount = rule.amountMinor

                let checkDesc = FetchDescriptor<LedgerEntry>(
                    predicate: #Predicate<LedgerEntry> { entry in
                        entry.amountMinor == targetAmount &&
                        entry.occurredAt >= startOfDay &&
                        entry.occurredAt < endOfDay
                    }
                )
                let existingEntries = (try? context.fetch(checkDesc)) ?? []
                let alreadyExists = existingEntries.contains { $0.note == note }

                if !alreadyExists && rule.isAutoCommit {
                    let draft = TransactionDraft(
                        kind: rule.kind,
                        amountMinor: rule.amountMinor,
                        categoryName: rule.categoryName,
                        categorySourceIdentifier: rule.categorySourceIdentifier,
                        note: note,
                        occurredAt: dueDate,
                        sourceAccount: sourceAccount,
                        destinationAccount: destAccount,
                        ledger: rule.ledger ?? sourceAccount.ledger
                    )
                    try TransactionWriter.save(draft: draft, in: context)
                    totalCreated += 1
                }

                rule.lastExecutedAt = dueDate
                rule.updatedAt = .now
            }
        }

        if totalCreated > 0 {
            try? context.save()
        }

        return totalCreated
    }
}
