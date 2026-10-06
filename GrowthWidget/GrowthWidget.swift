import SwiftUI
import WidgetKit

struct GrowthAdviceEntry: TimelineEntry {
    let date: Date
    let snapshot: GrowthWidgetSnapshot?
    let hidden: Bool
}
struct GrowthAdviceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GrowthAdviceEntry { GrowthAdviceEntry(date: Date(), snapshot: nil, hidden: false) }
    func getSnapshot(in context: Context, completion: @escaping (GrowthAdviceEntry) -> Void) { completion(entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GrowthAdviceEntry>) -> Void) { completion(Timeline(entries: [entry()], policy: .never)) }
    private func entry() -> GrowthAdviceEntry {
        GrowthAdviceEntry(date: Date(), snapshot: GrowthWidgetSnapshotStore.shared.read(), hidden: GrowthWidgetSnapshotStore.shared.hidden)
    }
}
@main struct GrowthAdviceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GrowthWidgetSnapshotStore.kind, provider: GrowthAdviceProvider()) { entry in
            GrowthAdviceCard(snapshot: entry.snapshot, hidden: entry.hidden)
                .containerBackground(AppTheme.canvas, for: .widget)
        }
        .configurationDisplayName("改进自己")
        .description("语音问问过去的自己，查看最近回答的行动建议。")
        .supportedFamilies([.systemMedium])
    }
}
