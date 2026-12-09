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
        let amountText = "\(sign)\(MoneyValue.formatted(rule.amountMinor, currencyCode: rule.currencyCode))"
        content.body = rule.isAutoCommit
            ? "【\(rule.name)】\(amountText)，打开 App 后按计划入账（\(rule.accountName)）"
            : "【\(rule.name)】\(amountText) 待确认，请打开 App 的周期记账核对入账（\(rule.accountName)）"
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

    static func amountMinor(from text: String) -> Int64? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "．", with: ".")
        guard normalized.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let minor = MoneyValue.minorUnits(from: normalized, allowsNegative: false), minor > 0 else { return nil }
        return minor
    }

    struct PendingOccurrence: Identifiable {
        let rule: RecurringRule
        let dueDate: Date
        let remainingCount: Int
        var id: String { occurrenceIdentifier(rule: rule, dueDate: dueDate) }
    }

    // Present the oldest occurrence first. Advancing the cursor cannot hide earlier bills.
    static func pendingOccurrences(rules: [RecurringRule], now: Date = .now) -> [PendingOccurrence] {
        rules.filter { $0.isEnabled && !$0.isAutoCommit }.compactMap { rule in
            let dates = calculateDueDates(rule: rule, to: now)
            guard let first = dates.first else { return nil }
            return PendingOccurrence(rule: rule, dueDate: first, remainingCount: dates.count)
        }.sorted { $0.dueDate < $1.dueDate }
    }

    static func occurrenceIdentifier(rule: RecurringRule, dueDate: Date) -> String {
        "recurring:\(rule.id.uuidString):\(Int64(dueDate.timeIntervalSince1970))"
    }

    @MainActor
    @discardableResult
    static func confirm(_ occurrence: PendingOccurrence, in context: ModelContext, now: Date = .now) throws -> LedgerEntry {
        let rule = occurrence.rule
        guard rule.isEnabled, !rule.isAutoCommit,
              calculateDueDates(rule: rule, to: now).first == occurrence.dueDate else {
            throw RecurringExecutionError.noLongerPending
        }
        let accounts = try context.fetch(FetchDescriptor<Account>())
        var candidates = try occurrenceCandidates(rule: rule, dates: [occurrence.dueDate], in: context)
        return try commit(rule: rule, dueDate: occurrence.dueDate, accounts: accounts, candidates: &candidates, in: context).entry
    }

    private struct OccurrenceCandidates {
        var byIdentifier: [String: LedgerEntry] = [:]
        var legacyByDate: [Date: [LedgerEntry]] = [:]
    }

    @MainActor
    private static func occurrenceCandidates(
        rule: RecurringRule, dates: [Date], in context: ModelContext
    ) throws -> OccurrenceCandidates {
        try occurrenceCandidates(dueRules: [(rule, dates)], in: context)
    }

    @MainActor
    private static func occurrenceCandidates(
        dueRules: [(rule: RecurringRule, dates: [Date])], in context: ModelContext
    ) throws -> OccurrenceCandidates {
        var identifiers: [String?] = []
        var dateSet = Set<Date>()
        for (rule, dates) in dueRules {
            for date in dates {
                identifiers.append(occurrenceIdentifier(rule: rule, dueDate: date))
                dateSet.insert(date)
            }
        }
        guard !identifiers.isEmpty else { return OccurrenceCandidates() }
        let dates = Array(dateSet)
        var descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate {
            identifiers.contains($0.sourceIdentifier) || ($0.sourceIdentifier == nil && dates.contains($0.occurredAt))
        })
        descriptor.relationshipKeyPathsForPrefetching = [\.postings]
        var candidates = OccurrenceCandidates()
        for entry in try context.fetch(descriptor) {
            if let identifier = entry.sourceIdentifier {
                if candidates.byIdentifier[identifier] == nil {
                    candidates.byIdentifier[identifier] = entry
                }
            } else {
                candidates.legacyByDate[entry.occurredAt, default: []].append(entry)
            }
        }
        return candidates
    }

    @MainActor
    private static func commit(
        rule: RecurringRule, dueDate: Date, accounts: [Account],
        candidates: inout OccurrenceCandidates, in context: ModelContext
    ) throws -> (entry: LedgerEntry, created: Bool) {
        // Names are a legacy fallback within the rule's ledger only. A missing UUID
        // must never silently charge another account with the same name.
        func resolve(id: UUID?, name: String?) -> Account? {
            if let id { return accounts.first { $0.id == id } }
            guard let name else { return nil }
            let matches = accounts.filter { $0.name == name && (rule.ledger == nil || $0.ledger?.id == rule.ledger?.id) }
            return matches.count == 1 ? matches.first : nil
        }
        guard let source = resolve(id: rule.accountID, name: rule.accountName),
              !source.isArchived, let ledger = source.ledger, !ledger.isArchived else {
            throw RecurringExecutionError.unavailableAccount
        }
        if let ruleLedger = rule.ledger, ledger.id != ruleLedger.id {
            throw RecurringExecutionError.unavailableAccount
        }
        let destination = resolve(id: rule.destinationAccountID, name: rule.destinationAccountName)
        if rule.kind == .transfer {
            guard let destination, !destination.isArchived, destination.ledger?.isArchived == false else {
                throw RecurringExecutionError.unavailableAccount
            }
        }
        let identifier = occurrenceIdentifier(rule: rule, dueDate: dueDate)
        let previousCursor = rule.lastExecutedAt
        let previousUpdatedAt = rule.updatedAt
        rule.lastExecutedAt = dueDate
        rule.updatedAt = .now
        do {
            if let existing = candidates.byIdentifier[identifier] {
                try context.save()
                return (existing, false)
            }
            // Preserve compatibility with occurrences created before stable IDs existed.
            let legacy = candidates.legacyByDate[dueDate] ?? []
            if let existing = legacy.first(where: {
                $0.sourceIdentifier == nil && $0.note == rule.formattedEntryNote()
                    && $0.amountMinor == rule.amountMinor && $0.kind == rule.kind
                    && $0.postings.contains { $0.accountIdentifier == source.id }
            }) {
                existing.sourceIdentifier = identifier
                try context.save()
                candidates.byIdentifier[identifier] = existing
                return (existing, true)
            }
            // Rule cursor, entry, postings and change event are persisted together.
            let saved = try TransactionWriter.save(draft: TransactionDraft(
                kind: rule.kind, sourceIdentifier: identifier, amountMinor: rule.amountMinor,
                categoryName: rule.categoryName, categorySourceIdentifier: rule.categorySourceIdentifier,
                note: rule.formattedEntryNote(), occurredAt: dueDate,
                sourceAccount: source, destinationAccount: rule.kind == .transfer ? destination : nil,
                ledger: ledger
            ), in: context)
            candidates.byIdentifier[identifier] = saved
            return (saved, true)
        } catch {
            context.rollback()
            rule.lastExecutedAt = previousCursor
            rule.updatedAt = previousUpdatedAt
            throw error
        }
    }

    @MainActor
    static func repairLegacyManualCursors(rules: [RecurringRule], in context: ModelContext, defaults: UserDefaults = .standard) throws {
        for rule in rules where !rule.isAutoCommit {
            let key = "lovetool.recurring-manual-cursor.v1.\(rule.id.uuidString)"
            guard !defaults.bool(forKey: key) else { continue }
            if let cursor = rule.lastExecutedAt {
                let idPrefix = "recurring:\(rule.id.uuidString):"
                let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
                let actualDates = entries.filter { entry in
                    guard entry.occurredAt <= cursor else { return false }
                    if entry.sourceIdentifier?.hasPrefix(idPrefix) == true { return true }
                    return entry.sourceIdentifier == nil && entry.kind == rule.kind
                        && entry.amountMinor == rule.amountMinor && entry.note == rule.formattedEntryNote()
                        && entry.postings.contains { posting in
                            if let id = rule.accountID { return posting.accountIdentifier == id }
                            return posting.account?.name == rule.accountName && posting.account?.ledger?.id == rule.ledger?.id
                        }
                }.map(\.occurredAt)
                // Old versions advanced manual cursors without writing an entry.
                // Restore missing occurrences as pending; never automatically charge them.
                rule.lastExecutedAt = actualDates.max()
                do { try context.save() }
                catch { context.rollback(); rule.lastExecutedAt = cursor; throw error }
            }
            defaults.set(true, forKey: key)
        }
    }

    @MainActor
    @discardableResult
    static func catchUp(in context: ModelContext, now: Date = .now) throws -> Int {
        let trace = PerformanceTrace.begin("RecurringCatchUp")
        defer { trace.end() }
        let rules = try context.fetch(FetchDescriptor<RecurringRule>())
        try repairLegacyManualCursors(rules: rules, in: context)
        let dueRules: [(rule: RecurringRule, dates: [Date])] = rules.compactMap { rule in
            guard rule.isEnabled && rule.isAutoCommit else { return nil }
            let dates = calculateDueDates(rule: rule, to: now)
            return dates.isEmpty ? nil : (rule, dates)
        }
        guard !dueRules.isEmpty else { return 0 }
        let accounts = try context.fetch(FetchDescriptor<Account>())
        var candidates = try occurrenceCandidates(dueRules: dueRules, in: context)
        var created = 0
        for (rule, dates) in dueRules {
            for date in dates {
                if try commit(rule: rule, dueDate: date, accounts: accounts, candidates: &candidates, in: context).created {
                    created += 1
                }
            }
        }
        return created
    }
}

enum RecurringExecutionError: LocalizedError {
    case noLongerPending
    case unavailableAccount
    var errorDescription: String? {
        switch self {
        case .noLongerPending: "这笔周期账目已处理或规则已更改，请刷新后重试"
        case .unavailableAccount: "周期规则的账户或账本不可用，请先编辑规则选择有效账户"
        }
    }
}
