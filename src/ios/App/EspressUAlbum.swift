// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import ImageIO

struct EspressUScreenshot: Identifiable, Equatable {
    let url: URL
    let date: Date
    let game: String
    var id: String { url.lastPathComponent }
}

/// Screenshots of the game, kept as JPEG files in the app's Documents/Screenshots folder.
/// The file name is the time taken, two underscores, then the game's name.
@MainActor
final class EspressUScreenshots: ObservableObject {
    static let shared = EspressUScreenshots()

    @Published private(set) var items: [EspressUScreenshot] = []

    private static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Screenshots", isDirectory: true)
    }

    private static let stampFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    init() { reload() }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        items = urls
            .filter { $0.pathExtension.lowercased() == "jpg" }
            .compactMap(Self.parse)
            .sorted { $0.date > $1.date }
    }

    /// Takes a picture of the game's TV screen as it is on the display right now.
    @discardableResult
    func captureGame(named game: String) -> Bool {
        let view = DisplayRouter.shared.tvRenderView
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1, let window = view.window else { return false }

        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            view.drawHierarchy(in: bounds, afterScreenUpdates: false)
        }
        guard let data = image.jpegData(compressionQuality: 0.92) else { return false }

        let cleaned = game
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|_"))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = String(cleaned.prefix(60))
        let file = "\(Self.stampFormat.string(from: Date()))__\(name).jpg"

        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: Self.folder.appendingPathComponent(file), options: .atomic)
        } catch {
            return false
        }
        reload()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        return true
    }

    func delete(_ item: EspressUScreenshot) {
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }

    private static func parse(_ url: URL) -> EspressUScreenshot? {
        let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy: "__")
        guard let stamp = parts.first, let date = stampFormat.date(from: stamp) else { return nil }
        return EspressUScreenshot(url: url, date: date, game: parts.count > 1 ? parts[1] : "")
    }
}

private func espressUThumbnail(url: URL, maxPixel: Int) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return UIImage(cgImage: cg)
}

private struct EspressUThumbnail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.12)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: url) {
            let target = url
            image = await Task.detached(priority: .utility) {
                espressUThumbnail(url: target, maxPixel: 480)
            }.value
        }
    }
}

struct EspressUAlbumView: View {
    @ObservedObject private var store = EspressUScreenshots.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selected: EspressUScreenshot?

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        NavigationView {
            ScrollView {
                if store.items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 34))
                            .foregroundColor(EspressUTheme.brownMid)
                        Text("No screenshots yet.")
                            .font(.headline)
                            .foregroundColor(EspressUTheme.brownDarkest)
                        Text("While a game is running, open the HOME menu and choose Take screenshot.")
                            .font(.subheadline)
                            .foregroundColor(EspressUTheme.brownMid)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    .padding(.horizontal, 24)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(store.items) { item in
                            Button { selected = item } label: {
                                EspressUThumbnail(url: item.url)
                                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.game.isEmpty ? "Screenshot" : "Screenshot of \(item.game)")
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { store.reload() }
        .fullScreenCover(item: $selected) { item in
            EspressUScreenshotViewer(item: item)
        }
    }
}

private struct EspressUScreenshotViewer: View {
    let item: EspressUScreenshot
    private let image: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    init(item: EspressUScreenshot) {
        self.item = item
        self.image = UIImage(contentsOfFile: item.url.path)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
            VStack {
                HStack(spacing: 18) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                    Spacer()
                    ShareLink(item: item.url) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share")
                    Button { confirmDelete = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Delete")
                }
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                Spacer()
                VStack(spacing: 2) {
                    if !item.game.isEmpty {
                        Text(item.game).font(.headline)
                    }
                    Text(item.date, format: .dateTime.day().month().year().hour().minute())
                        .font(.subheadline)
                        .opacity(0.7)
                }
                .foregroundColor(.white)
                .padding(.bottom, 16)
            }
        }
        .confirmationDialog("Delete this screenshot?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                EspressUScreenshots.shared.delete(item)
                dismiss()
            }
        }
        .environment(\.colorScheme, .dark)
    }
}
