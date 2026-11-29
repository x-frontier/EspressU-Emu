// SPDX-License-Identifier: MPL-2.0

import Foundation

/// How games are pictured on the home screen (Settings → Graphics → Home screen icons).
enum EspressUIconStyle: String, CaseIterable {
    /// The cover as it is.
    case boxArt
    /// The box art cropped to a square, keeping the top.
    case squareBoxArt
    /// The icon the game itself carries in its own files, like the Wii U menu shows.
    case gameIcon

    static let key = "espressu.icons.style"

    static var current: EspressUIconStyle {
        EspressUIconStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .boxArt
    }

    var title: String {
        switch self {
        case .boxArt: return loc("Box art")
        case .squareBoxArt: return loc("Square box art")
        case .gameIcon: return loc("Game icon")
        }
    }

    var summary: String {
        switch self {
        case .boxArt:
            return loc("The cover, as it comes.")
        case .squareBoxArt:
            return loc("The cover cropped to a square, keeping the top where the title is.")
        case .gameIcon:
            return loc("The icon stored in the game's own files. Only games kept as a folder have one; the others keep their box art.")
        }
    }
}
