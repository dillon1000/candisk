import Foundation
import SwiftUI

struct SunburstSegment: Identifiable {
    let id: UUID
    /// Nil for synthetic segments that merge many tiny siblings into one
    /// wedge — those have no single item to select or highlight.
    let itemID: UUID?
    let name: String
    let byteCount: Int64
    let depth: Int
    let startAngle: Angle
    let endAngle: Angle
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    /// Angular position of the segment's midpoint, 0...1 around the wheel.
    /// Drives the rainbow hue so children stay in their parent's color band.
    let fraction: Double
    let isAggregate: Bool

    var midAngleRadians: CGFloat {
        CGFloat((startAngle.radians + endAngle.radians) / 2)
    }

    var angularWidth: Double {
        endAngle.radians - startAngle.radians
    }

    var color: Color {
        DiskColorPalette.sectorColor(fraction: fraction, depth: depth, isAggregate: isAggregate)
    }

    var innerColor: Color {
        DiskColorPalette.sectorInnerColor(fraction: fraction, depth: depth, isAggregate: isAggregate)
    }

    var highlightColor: Color {
        DiskColorPalette.sectorHighlightColor(fraction: fraction, depth: depth, isAggregate: isAggregate)
    }
}
