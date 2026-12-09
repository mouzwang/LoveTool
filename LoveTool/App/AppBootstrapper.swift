import Foundation
import SwiftData

enum AppBootstrapper {

    static func prepare(in container: ModelContainer) async {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            prepareSynchronously(in: context)
        }.value
    }

    private static func prepareSynchronously(in context: ModelContext) {
        do {
            let isUITestingReset = ProcessInfo.processInfo.arguments.contains("-ui-testing-reset")

            var ledgerDescriptor = FetchDescriptor<Ledger>()
            ledgerDescriptor.fetchLimit = 1
            if try context.fetch(ledgerDescriptor).first != nil { return }

            let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
            context.insert(ledger)

            let expenseCategories = [
                ("default:expense:food", "餐饮", "fork.knife", "27C76F"),
                ("default:expense:shopping", "购物", "bag", "27C76F"),
                ("default:expense:clothing", "服饰", "tshirt", "27C76F"),
                ("default:expense:daily", "日用", "cart", "27C76F"),
                ("default:expense:digital", "数码", "iphone", "27C76F"),
                ("default:expense:housing", "住房", "house", "27C76F"),
                ("default:expense:transport", "交通", "car", "27C76F"),
                ("default:expense:entertainment", "娱乐", "gamecontroller", "27C76F"),
                ("default:expense:medical", "医疗", "cross.case", "27C76F"),
                ("default:expense:travel", "旅行", "airplane", "27C76F")
            ]
            let incomeCategories = [
                ("default:income:salary", "工资", "banknote", "F66052"),
                ("default:income:bonus", "奖金", "gift", "F66052"),
                ("default:income:part-time", "兼职", "briefcase", "F66052"),
                ("default:income:investment", "投资", "chart.line.uptrend.xyaxis", "F66052"),
                ("default:income:other", "其他收入", "plus.circle", "F66052")
            ]

            for (index, item) in expenseCategories.enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: item.0,
                        name: item.1,
                        kind: .expense,
                        systemSymbol: item.2,
                        colorHex: item.3,
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            for (index, item) in incomeCategories.enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: item.0,
                        name: item.1,
                        kind: .income,
                        systemSymbol: item.2,
                        colorHex: item.3,
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            for (index, name) in ["三餐", "零食", "水果", "蔬菜"].enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: "default:expense:food:\(index)",
                        parentSourceIdentifier: "default:expense:food",
                        sourceLevel: 1,
                        name: name,
                        kind: .expense,
                        systemSymbol: "fork.knife",
                        colorHex: "27C76F",
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            try context.save()

            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-performance-fixture") {
                try seedPerformanceFixture(in: context, ledger: ledger)
            }
            #endif

            if isUITestingReset || ProcessInfo.processInfo.arguments.contains("-ui-testing-ai-mock") {
                let mockProfile = AIProviderProfile(
                    name: "测试模型",
                    apiBaseURL: "https://api.openai.com/v1",
                    apiKey: "sk-mock-key-for-ui-testing",
                    modelName: "gpt-4o-mini"
                )
                AIProviderStore.saveProfiles([mockProfile], activeID: mockProfile.id)
            }
        } catch {
            assertionFailure("初始化默认数据失败：\(error.localizedDescription)")
        }
    }

    #if DEBUG
    private static func seedPerformanceFixture(in context: ModelContext, ledger: Ledger) throws {
        let accounts: [Account] = (0..<60).map { index in
            let account = Account(
                name: "性能账户\(index + 1)",
                kind: index.isMultiple(of: 3) ? .mobileWallet : .debitCard,
                group: AccountGroup.allCases[index % AccountGroup.allCases.count],
                typeName: index.isMultiple(of: 3) ? "网络账户" : "储蓄卡",
                systemSymbol: index.isMultiple(of: 3) ? "wallet.pass" : "creditcard",
                colorHex: "568BFF",
                openingBalanceMinor: 0,
                currentBalanceMinor: 0,
                sortOrder: index,
                ledger: ledger
            )
            context.insert(account)
            return account
        }

        let existingCategoryCount = (try? context.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
        if existingCategoryCount < 250 {
            for index in existingCategoryCount..<250 {
                context.insert(LedgerCategory(
                    sourceIdentifier: "performance:category:\(index)",
                    name: "性能分类\(index + 1)",
                    kind: index.isMultiple(of: 7) ? .income : .expense,
                    systemSymbol: "tag",
                    colorHex: index.isMultiple(of: 7) ? "F66052" : "27C76F",
                    sortOrder: index,
                    ledger: ledger
                ))
            }
        }
        try context.save()

        let calendar = Calendar(identifier: .gregorian)
        let currentMonth = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        var balances = Array(repeating: Int64.zero, count: accounts.count)

        for index in 0..<18_000 {
            let monthOffset = index < 1_200 ? 0 : -((index - 1_200) % 24)
            let monthStart = calendar.date(byAdding: .month, value: monthOffset, to: currentMonth) ?? currentMonth
            let dayOffset = index % 28
            let secondOffset = (index * 37) % 86_400
            let date = calendar.date(byAdding: .second, value: secondOffset, to:
                calendar.date(byAdding: .day, value: dayOffset, to: monthStart) ?? monthStart
            ) ?? monthStart
            let isIncome = index.isMultiple(of: 7)
            let kind: EntryKind = isIncome ? .income : .expense
            let amount = Int64(100 + (index % 10_000))
            let accountIndex = index % accounts.count
            let account = accounts[accountIndex]
            let entry = LedgerEntry(
                sourceIdentifier: "performance:entry:\(index)",
                categorySourceIdentifier: "performance:category:\(index % 250)",
                kind: kind,
                amountMinor: amount,
                categoryName: "性能分类\((index % 250) + 1)",
                accountDisplayText: account.name,
                note: String(format: "性能流水-%05d", index),
                occurredAt: date,
                createdAt: date,
                updatedAt: date,
                ledger: ledger
            )
            context.insert(entry)
            let postingAmount = isIncome ? amount : -amount
            context.insert(Posting(amountMinor: postingAmount, createdAt: date, account: account, entry: entry))
            balances[accountIndex] += postingAmount

            if (index + 1).isMultiple(of: 1_000) {
                try context.save()
            }
        }

        for (index, account) in accounts.enumerated() {
            account.currentBalanceMinor = balances[index]
        }
        try context.save()
    }
    #endif

}
