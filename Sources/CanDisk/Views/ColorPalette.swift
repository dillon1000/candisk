import SwiftUI

enum DiskColorPalette {
    static let windowBackgroundTop = Color(red: 0.165, green: 0.180, blue: 0.215)
    static let windowBackgroundBottom = Color(red: 0.108, green: 0.118, blue: 0.145)
    static let windowBackground = Color(red: 0.135, green: 0.148, blue: 0.180)
    static let panelBackground = Color(red: 0.110, green: 0.123, blue: 0.150)
    static let hubTop = Color(red: 0.205, green: 0.220, blue: 0.258)
    static let hubBottom = Color(red: 0.128, green: 0.138, blue: 0.168)
    static let subtleStroke = Color.white.opacity(0.08)
    static let textPrimary = Color(red: 0.905, green: 0.910, blue: 0.935)
    static let textSecondary = Color(red: 0.610, green: 0.630, blue: 0.680)
    static let textMuted = Color(red: 0.400, green: 0.425, blue: 0.470)
    static let accent = Color(red: 0.360, green: 0.560, blue: 0.960)
    static let inactive = Color(red: 0.360, green: 0.385, blue: 0.415)

    /// DaisyDisk-style rainbow: angular position around the wheel picks the hue,
    /// running violet at the start of the circle through blue, green, and orange
    /// to red at the end. Deeper rings get lighter and less saturated.
    static func sectorColor(fraction: Double, depth: Int, isAggregate: Bool) -> Color {
        if isAggregate {
            return inactive.opacity(max(0.5, 0.78 - Double(depth) * 0.05))
        }

        let clamped = min(max(fraction, 0), 1)
        let hue = 0.78 * (1.0 - clamped)
        let saturation = max(0.42, 0.74 - Double(depth) * 0.055)
        let brightness = min(0.96, 0.80 + Double(depth) * 0.028)
        return Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// Darker variant used at the inner edge of a segment so each ring
    /// appears lit from the outside, the way DaisyDisk's wheel reads.
    static func sectorInnerColor(fraction: Double, depth: Int, isAggregate: Bool) -> Color {
        if isAggregate {
            return Color(red: 0.235, green: 0.252, blue: 0.275)
        }

        let clamped = min(max(fraction, 0), 1)
        let hue = 0.78 * (1.0 - clamped)
        let saturation = min(0.9, 0.80 - Double(depth) * 0.04)
        let brightness = max(0.34, 0.56 + Double(depth) * 0.028)
        return Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// Bright variant used when a segment is hovered.
    static func sectorHighlightColor(fraction: Double, depth: Int, isAggregate: Bool) -> Color {
        if isAggregate {
            return Color(red: 0.52, green: 0.55, blue: 0.60)
        }

        let clamped = min(max(fraction, 0), 1)
        let hue = 0.78 * (1.0 - clamped)
        return Color(hue: hue, saturation: 0.58, brightness: 1.0)
    }

    /// Gradient sweeping the full rainbow, for chrome accents like the
    /// scanning wheel and capacity bars.
    static var rainbowGradient: Gradient {
        Gradient(colors: stride(from: 0.0, through: 1.0, by: 0.125).map {
            sectorColor(fraction: $0, depth: 0, isAggregate: false)
        })
    }
}
