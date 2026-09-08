import SwiftData
import SwiftUI

struct StatisticsView: View {
    @Query private var entries: [LedgerEntry]
    @State private var period = "月"

    init() {
        let interval = Calendar.current.dateInterval(of: .month, for: Date.now)
        let start = interval?.start ?? Date.now
        let end = interval?.end ?? Date.now
        let confirmed = EntryStatus.confirmed.rawValue
        _entries = Query(
            filter: #Predicate<LedgerEntry> { entry in
                entry.statusRaw == confirmed && entry.occurredAt >= start && entry.occurredAt < end
            }
        )
    }

    private var summary: LedgerMonthSummary {
        LedgerMath.monthSummary(entries: entries, containing: .now)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("统计")
                            .font(.system(size: 28, weight: .bold))
                        Spacer()
                        Button("筛选") {}
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Picker("统计周期", selection: $period) {
                        ForEach(["周", "月", "年", "全部", "范围"], id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)

                    SummaryCard(
                        title: "收支统计",
                        value: MoneyValue.formatted(summary.expenseMinor),
                        firstFooter: "收入 \(MoneyValue.formatted(summary.incomeMinor))",
                        secondFooter: "结余 \(MoneyValue.formatted(summary.balanceMinor))",
                        tint: AppTheme.blue
                    )

                    VStack(spacing: 14) {
                        Image(systemName: "chart.bar")
                            .font(.system(size: 72, weight: .thin))
                            .foregroundStyle(Color(hex: "D9D9DC"))
                        Text(entries.isEmpty ? "暂无统计数据" : "图表计算将在统计迭代中补齐")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                    .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                }
                .padding(16)
                .padding(.bottom, 90)
            }
            .background(AppTheme.canvas)
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
