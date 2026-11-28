// SPDX-License-Identifier: MPL-2.0

import SwiftUI

/// One post in the news feed.
///
/// The feed is `news.json` in the project's GitHub repo. The app only ever reads it, so only
/// people with write access to that repo can publish news. The newest post goes first in the file.
struct EspressUNewsItem: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    let date: String?
}

private struct EspressUNewsFeed: Codable {
    let items: [EspressUNewsItem]
}

@MainActor
final class EspressUNewsStore: ObservableObject {
    static let shared = EspressUNewsStore()

    /// Where the feed lives. Change this if the repo is renamed or moved.
    static let feedURL = URL(string: "https://raw.githubusercontent.com/x-frontier/EspressU-Emu/main/news.json")!
    private static let lastSeenKey = "espressu.news.lastSeenId"

    @Published private(set) var items: [EspressUNewsItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false
    @Published private(set) var lastSeenId: String = UserDefaults.standard.string(forKey: EspressUNewsStore.lastSeenKey) ?? ""

    /// True when the newest post is one this device hasn't opened yet.
    var hasUnread: Bool {
        guard let newest = items.first else { return false }
        return newest.id != lastSeenId
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        var request = URLRequest(url: Self.feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                failed = true
                return
            }
            items = try JSONDecoder().decode(EspressUNewsFeed.self, from: data).items
            failed = false
        } catch {
            failed = true
        }
    }

    func markSeen() {
        guard let newest = items.first else { return }
        lastSeenId = newest.id
        UserDefaults.standard.set(newest.id, forKey: Self.lastSeenKey)
    }
}

struct EspressUNewsView: View {
    @ObservedObject private var store = EspressUNewsStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if store.items.isEmpty {
                        emptyState
                    } else {
                        ForEach(store.items) { item in
                            card(item)
                        }
                    }
                }
                .padding(16)
            }
            .refreshable { await store.refresh() }
            .navigationTitle("News")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .task {
            await store.refresh()
            store.markSeen()
        }
        .onDisappear { store.markSeen() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            if store.isLoading {
                ProgressView()
            } else {
                Image(systemName: store.failed ? "wifi.slash" : "newspaper")
                    .font(.system(size: 34))
                    .foregroundColor(EspressUTheme.brownMid)
                Text(store.failed ? "Couldn't load the news. Check your connection and pull down to refresh."
                                  : "No news yet.")
                    .font(.subheadline)
                    .foregroundColor(EspressUTheme.brownMid)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, 24)
    }

    private func card(_ item: EspressUNewsItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let date = item.date {
                Text(date)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(EspressUTheme.accentText)
            }
            Text(item.title)
                .font(.headline)
                .foregroundColor(EspressUTheme.brownDarkest)
            Text(LocalizedStringKey(item.body))
                .font(.subheadline)
                .foregroundColor(EspressUTheme.brownDark)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(EspressUTheme.wrapper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
