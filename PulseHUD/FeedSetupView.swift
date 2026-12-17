#if os(macOS)
import SwiftUI

/// One feed on the setup screen: a field for its link, or its sync status once connected.
struct FeedSetup: View {
    let feed: CalendarFeed
    /// The link being entered. It is saved by "Save & Continue".
    @Binding var address: String

    @State private var showsCompleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("\(feed.source.title) Calendar Feed", systemImage: feed.source.symbol)
                .font(.headline)

            if feed.isConnected {
                connected
            } else {
                TextField("webcal:// or https:// link to an .ics feed", text: $address)
                    .textFieldStyle(.roundedBorder)
                Text(feed.source.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let message = feed.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !feed.completed.isEmpty {
                completedList
            }
        }
    }

    private var connected: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Connected\(feed.host.map { " to \($0)" } ?? "")")
                Text(feed.lastSynced.map { "Synced \($0.formatted(date: .abbreviated, time: .shortened)) · \(feed.active.count) open deadlines" } ?? "Not synced yet")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            Spacer()
            if feed.isSyncing {
                ProgressView().controlSize(.small)
            }
            Button("Sync Now") {
                Task { await feed.sync() }
            }
            .disabled(feed.isSyncing)
            Button("Disconnect", role: .destructive) {
                feed.disconnect()
                address = ""
            }
        }
    }

    private var completedList: some View {
        DisclosureGroup("Completed (\(feed.completed.count))", isExpanded: $showsCompleted) {
            VStack(spacing: 6) {
                ForEach(feed.completed) { event in
                    HStack {
                        Text(event.title).lineLimit(1)
                        Spacer()
                        Button("Restore") { feed.setCompleted(event, false) }
                            .controlSize(.small)
                    }
                }
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }
}

extension FeedSource {
    var symbol: String { self == .managebac ? "graduationcap.fill" : "globe" }
}
#endif
