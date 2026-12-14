//
//  ZipTheme.swift
//  Zipline
//
//  Appearance (light / dark / system), the player's accent color and the
//  concrete colors used by the board canvas.
//

import Combine
import Foundation
import SwiftUI

// MARK: - Appearance

enum ZipAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: - Settings

/// User-facing preferences, persisted in `UserDefaults`.
final class ZipSettings: ObservableObject {

    private enum Keys {
        static let accent = "zip.settings.accent"
        static let appearance = "zip.settings.appearance"
        static let haptics = "zip.settings.haptics"
        static let liveActivityEnabled = "zip.settings.liveActivityEnabled"
        static let dailyReminderEnabled = "zip.settings.dailyReminderEnabled"
        static let dailyReminderTime = "zip.settings.dailyReminderTime"
    }

    @Published var accent: ZipAccent {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: Keys.accent) }
    }

    @Published var appearance: ZipAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Keys.haptics) }
    }

    @Published var liveActivityEnabled: Bool {
        didSet { UserDefaults.standard.set(liveActivityEnabled, forKey: Keys.liveActivityEnabled) }
    }

    @Published var dailyReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(dailyReminderEnabled, forKey: Keys.dailyReminderEnabled) }
    }

    @Published var dailyReminderTime: Date {
        didSet { UserDefaults.standard.set(dailyReminderTime, forKey: Keys.dailyReminderTime) }
    }

    init() {
        let defaults = UserDefaults.standard

        accent = defaults.string(forKey: Keys.accent)
            .flatMap(ZipAccent.init(rawValue:)) ?? .violet

        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(ZipAppearance.init(rawValue:)) ?? .system

        hapticsEnabled = defaults.object(forKey: Keys.haptics) as? Bool ?? true
        liveActivityEnabled = defaults.object(forKey: Keys.liveActivityEnabled) as? Bool ?? true
        dailyReminderEnabled = defaults.object(forKey: Keys.dailyReminderEnabled) as? Bool ?? false
        dailyReminderTime = defaults.object(forKey: Keys.dailyReminderTime) as? Date
            ?? Calendar.current.date(from: DateComponents(hour: 19, minute: 0))
            ?? .now
    }
}

extension View {
    /// Applies the player's accent color and light / dark preference.
    func zipThemed(_ settings: ZipSettings) -> some View {
        self
            .tint(settings.accent.color)
            .preferredColorScheme(settings.appearance.colorScheme)
    }
}

// MARK: - Board palette

/// Fixed (non-dynamic) colors for drawing inside `Canvas`.
///
/// `Canvas` can resolve dynamic UIKit colors against the wrong trait
/// collection when the app forces light or dark mode, so the board is drawn
/// with explicit RGB values chosen from the current color scheme.
struct ZipPalette {

    let accent: Color
    let boardBackground: Color
    let cell: Color
    let cellVisited: Color
    let wall: Color
    let markerIdle: Color
    let markerIdleText: Color
    let markerNext: Color
    let hint: Color
    let danger: Color
    let eye: Color

    init(accent choice: ZipAccent, scheme: ColorScheme) {
        let tint = choice.rgb
        accent = choice.color

        func blend(
            _ base: (Double, Double, Double),
            amount: Double
        ) -> Color {
            Color(
                red: base.0 + (tint.red - base.0) * amount,
                green: base.1 + (tint.green - base.1) * amount,
                blue: base.2 + (tint.blue - base.2) * amount
            )
        }

        if scheme == .dark {
            boardBackground = blend((0.075, 0.07, 0.13), amount: 0.12)
            cell = Color.white.opacity(0.075)
            cellVisited = choice.color.opacity(0.20)
            wall = Color(red: 0.90, green: 0.89, blue: 1.0)
            markerIdle = Color.white.opacity(0.16)
            markerIdleText = Color.white.opacity(0.92)
            markerNext = Color.white
            hint = Color(red: 1.0, green: 0.80, blue: 0.25)
            danger = Color(red: 1.0, green: 0.38, blue: 0.36)
            eye = Color(red: 0.12, green: 0.10, blue: 0.25)
        } else {
            boardBackground = blend((0.93, 0.93, 0.97), amount: 0.12)
            cell = Color.white.opacity(0.90)
            cellVisited = choice.color.opacity(0.18)
            wall = Color(red: 0.16, green: 0.15, blue: 0.27)
            markerIdle = Color.black.opacity(0.08)
            markerIdleText = Color(red: 0.14, green: 0.13, blue: 0.22)
            markerNext = Color.white
            hint = Color(red: 0.96, green: 0.62, blue: 0.05)
            danger = Color(red: 0.92, green: 0.22, blue: 0.22)
            eye = Color(red: 0.12, green: 0.10, blue: 0.25)
        }
    }
}
