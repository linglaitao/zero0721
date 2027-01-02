import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DownloadWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadAttributes.self) { context in
            // Lock screen / banner presentation.
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.title).font(.headline).lineLimit(1).truncationMode(.middle)
                        Text(context.state.stage).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(context.state.label).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                DownloadBar(state: context.state)
                Text(context.state.detail).font(.caption).foregroundStyle(.secondary)
            }.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
                        Text(context.attributes.title)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.label)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.pink)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        DownloadBar(state: context.state)
                        HStack {
                            Text(context.state.stage)
                            Spacer()
                            Text(context.state.detail)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
            } compactTrailing: {
                Text(context.state.label)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
            }
        }
    }
}

private struct DownloadBar: View {
    let state: DownloadAttributes.ContentState
    var body: some View {
        if let fraction = state.fraction {
            ProgressView(value: fraction, total: 1)
                .progressViewStyle(.linear)
                .tint(.pink)
        } else {
            ProgressView()
                .progressViewStyle(.linear)
                .tint(.pink)
        }
    }
}
