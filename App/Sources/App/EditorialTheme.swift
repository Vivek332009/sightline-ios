import SwiftUI

/// Clicked-inspired warm editorial palette alongside an optional Obsidian dark studio mode.
public enum StudioThemeMode: String, CaseIterable, Sendable {
    case cream = "Studio Cream"
    case obsidian = "Obsidian Dark"
}

public struct EditorialPalette {
    public static let creamBg = Color(red: 247.0 / 255.0, green: 244.0 / 255.0, blue: 240.0 / 255.0)
    public static let blushSurface = Color(red: 244.0 / 255.0, green: 226.0 / 255.0, blue: 230.0 / 255.0)
    public static let maroon = Color(red: 75.0 / 255.0, green: 14.0 / 255.0, blue: 17.0 / 255.0)
    public static let frameYellow = Color(red: 1.0, green: 212.0 / 255.0, blue: 59.0 / 255.0)
    public static let obsidianBg = Color(red: 0.04, green: 0.04, blue: 0.05)

    public let mode: StudioThemeMode

    public init(mode: StudioThemeMode) {
        self.mode = mode
    }

    public var background: Color {
        mode == .cream ? Self.creamBg : Self.obsidianBg
    }

    public var primaryText: Color {
        mode == .cream ? Color(red: 26.0 / 255.0, green: 22.0 / 255.0, blue: 22.0 / 255.0) : .white
    }

    public var secondaryText: Color {
        mode == .cream ? Color(red: 112.0 / 255.0, green: 102.0 / 255.0, blue: 100.0 / 255.0) : .white.opacity(0.6)
    }

    public var cardSurface: Color {
        mode == .cream ? .white : Color.white.opacity(0.10)
    }

    public var accent: Color {
        mode == .cream ? Self.maroon : Self.frameYellow
    }

    public var onAccentText: Color {
        mode == .cream ? .white : .black
    }
}
