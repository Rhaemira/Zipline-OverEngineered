//
//  ZipAccent.swift
//  Shared between the Zipline app and the ZiplineWidgets extension.
//

import SwiftUI

/// The accent colors the player can choose from.
nonisolated enum ZipAccent: String, CaseIterable, Identifiable, Codable, Sendable {
    case violet
    case blue
    case teal
    case green
    case orange
    case pink
    case red

    var id: String { rawValue }

    var title: String {
        switch self {
        case .violet: "Violet"
        case .blue: "Blue"
        case .teal: "Teal"
        case .green: "Green"
        case .orange: "Orange"
        case .pink: "Pink"
        case .red: "Red"
        }
    }

    /// Raw sRGB components, so the board canvas can blend colors itself.
    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .violet: (0.49, 0.36, 1.00)
        case .blue: (0.20, 0.52, 1.00)
        case .teal: (0.10, 0.74, 0.74)
        case .green: (0.20, 0.78, 0.40)
        case .orange: (1.00, 0.58, 0.10)
        case .pink: (1.00, 0.33, 0.58)
        case .red: (0.98, 0.30, 0.28)
        }
    }

    var color: Color {
        let value = rgb
        return Color(red: value.red, green: value.green, blue: value.blue)
    }

    /// A lighter companion color used for highlights and gradients.
    var lightColor: Color {
        let value = rgb
        return Color(
            red: value.red + (1 - value.red) * 0.40,
            green: value.green + (1 - value.green) * 0.40,
            blue: value.blue + (1 - value.blue) * 0.40
        )
    }
}
