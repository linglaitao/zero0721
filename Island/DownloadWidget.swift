import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DownloadWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    Spacer()
                    Text(context.state.label).monospacedDigit()
                }
                DownloadBar(state: context.state)
                Text(context.state.stage).font(.caption).foregroundStyle(.secondary)
            }.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.stage, systemImage: "arrow.down.circle.fill").font(.caption)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.label).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text(context.attributes.title).font(.headline).lineLimit(1)
                        DownloadBar(state: context.state)
                    }.padding(.horizontal)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    ProgressView(value: context.state.fraction).progressViewStyle(.circular).tint(.pink)
                    Text(String(context.attributes.title.prefix(2))).font(.caption2)
                }
            } compactTrailing: {
                Text(context.state.label).font(.caption.monospacedDigit())
            } minimal: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
            }
        }
    }
}

private struct DownloadBar: View {
    let state: DownloadAttributes.ContentState
    var body: some View {
        ProgressView(value: state.percent == nil ? nil : state.fraction, total: 1)
            .progressViewStyle(.linear).tint(.pink)
    }
}
