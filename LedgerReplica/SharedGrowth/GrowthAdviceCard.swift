import SwiftUI

/// Shared by the real extension and the UI validation host.
struct GrowthAdviceCard: View {
    let snapshot: GrowthWidgetSnapshot?
    let hidden: Bool
    @Environment(\.dynamicTypeSize) private var dynamicType
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("改进自己", systemImage: "leaf.fill").font(.caption.bold()).foregroundStyle(AppTheme.expense)
                Spacer(minLength: 4)
                if let snapshot, !hidden { Text(snapshot.updatedAt, style: .time).font(.caption2).foregroundStyle(.secondary) }
            }
            if hidden {
                Text("桌面内容已隐藏").font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if let snapshot {
                Link(destination: snapshot.deepLink) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snapshot.question).font(.caption.bold()).lineLimit(1)
                        if snapshot.needsClarification { Text("需要补充的信息").font(.caption2).foregroundStyle(.secondary) }
                        if snapshot.points.isEmpty { Text("查看完整回答").font(.caption).foregroundStyle(.secondary) }
                        ForEach(Array(snapshot.points.prefix(dynamicType.isAccessibilitySize ? 1 : 3).enumerated()), id: \.offset) { index, point in
                            Text("\(index + 1). \(point)").font(.caption).lineLimit(dynamicType.isAccessibilitySize ? 2 : 1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).foregroundStyle(.primary)
                Spacer(minLength: 0)
            } else {
                Text("让过去的经验，帮助现在的自己").font(.subheadline.bold()).lineLimit(2)
                Text("点击语音提问，回答重点会显示在这里。").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }
            Link(destination: GrowthWidgetSnapshotStore.voiceURL) {
                Label("语音提问", systemImage: "mic.fill").font(.caption.bold()).foregroundStyle(AppTheme.blue)
            }.accessibilityIdentifier("growth_widget_voice")
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // A medium widget has a fixed height. Keep its action reachable at accessibility sizes;
            // the full conversation follows the user's uncapped system text size.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
