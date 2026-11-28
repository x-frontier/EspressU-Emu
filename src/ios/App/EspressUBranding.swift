// SPDX-License-Identifier: MPL-2.0

import SwiftUI

struct EspressULogo: View {
    var side: CGFloat = 120

    var body: some View {
        Image("AppIcon-preview")
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
            .accessibilityLabel("EspressU")
    }
}

/// Launch animation: black fades to a light ground, the app icon fades in, then crossfades to the
/// EspressU wordmark, holds, and fades out. Turned off in Settings (Play the launch intro).
struct EspressUIntroView: View {
    var isGameRunning: Bool = false
    var onFinished: () -> Void

    private static let minimumPlay: TimeInterval = 2.6

    @State private var ground: Double = 0
    @State private var iconOpacity: Double = 0
    @State private var wordOpacity: Double = 0
    @State private var fading = false
    @State private var finished = false
    @State private var shownAt = Date()
    @State private var sequence: Task<Void, Never>?

    private let lightGround = Color(red: 0.965, green: 0.965, blue: 0.965)

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * 0.30
            ZStack {
                Color.black.ignoresSafeArea()
                lightGround.opacity(ground).ignoresSafeArea()
                ZStack {
                    EspressULogo(side: side * 0.8)
                        .opacity(iconOpacity)
                    wordmark(side: side)
                        .opacity(wordOpacity)
                        .scaleEffect(0.96 + 0.04 * wordOpacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .opacity(fading ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .onAppear {
            shownAt = Date()
            sequence = Task { @MainActor in
                withAnimation(.easeInOut(duration: 0.6)) { ground = 1 }
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.5)) { iconOpacity = 1 }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.6)) {
                    iconOpacity = 0
                    wordOpacity = 1
                }
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                guard !Task.isCancelled else { return }
                finish()
            }
        }
        .onDisappear { sequence?.cancel() }
        .onValueChange(of: isGameRunning) { running in
            guard running else { return }
            let remaining = max(0, Self.minimumPlay - Date().timeIntervalSince(shownAt))
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { finish() }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Skips the intro.")
    }

    private func wordmark(side: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text("Espress").foregroundColor(Color(white: 0.55))
            Text("U").foregroundColor(EspressUTheme.pixelBlue)
        }
        .font(.system(size: side * 0.34, weight: .heavy, design: .rounded))
        .accessibilityLabel("EspressU")
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        sequence?.cancel()
        withAnimation(.easeOut(duration: 0.35)) { fading = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onFinished() }
    }
}
