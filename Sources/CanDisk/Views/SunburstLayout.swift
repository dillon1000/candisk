import CanDiskCore
import SwiftUI

enum SunburstLayout {
    static let startRadians = -Double.pi * 0.95
    static let totalSpanRadians = Double.pi * 2
    nonisolated(unsafe) private static var segmentCache: [SegmentCacheKey: [SunburstSegment]] = [:]

    static func segments(for root: DiskItem, in size: CGSize) -> [SunburstSegment] {
        let key = SegmentCacheKey(root: root, size: size)
        if let cached = segmentCache[key] {
            return cached
        }

        let diameter = min(size.width, size.height)
        guard diameter > 180, root.byteCount > 0 else {
            return []
        }

        let outerRadius = diameter * 0.42
        let innerRadius = outerRadius * 0.25
        let maximumDepth = 6
        let ringThickness = (outerRadius - innerRadius) / CGFloat(maximumDepth)
        var segments: [SunburstSegment] = []

        appendSegments(
            for: root.sortedChildren,
            parentBytes: max(root.childTotal, root.byteCount),
            depth: 0,
            start: startRadians,
            end: startRadians + totalSpanRadians,
            innerRadius: innerRadius,
            ringThickness: ringThickness,
            maximumDepth: maximumDepth,
            into: &segments
        )

        if segmentCache.count > 80 {
            segmentCache.removeAll(keepingCapacity: true)
        }
        segmentCache[key] = segments
        return segments
    }

    static func centerRadius(in size: CGSize) -> CGFloat {
        min(size.width, size.height) * 0.42 * 0.23
    }

    /// Colors for a node's direct children, matching the hues those children
    /// receive on the wheel's innermost ring.
    static func legendColors(for parent: DiskItem) -> [UUID: Color] {
        let children = parent.sortedChildren
        let visibleBytes = max(parent.childTotal, parent.byteCount)
        guard visibleBytes > 0 else {
            return [:]
        }

        var colors: [UUID: Color] = [:]
        var cursor = 0.0

        for child in children {
            let fraction = max(0.002, Double(child.byteCount) / Double(visibleBytes))
            let midpoint = cursor + fraction / 2
            colors[child.id] = DiskColorPalette.sectorColor(
                fraction: midpoint,
                depth: 0,
                isAggregate: child.kind == .aggregate
            )
            cursor += fraction
        }

        return colors
    }

    static func hitTest(location: CGPoint, size: CGSize, segments: [SunburstSegment]) -> UUID? {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let dx = location.x - center.x
        let dy = location.y - center.y
        let radius = hypot(dx, dy)
        let angle = normalizedAngle(Double(atan2(dy, dx)))

        return segments
            .filter { segment in
                segment.itemID != nil &&
                    radius >= segment.innerRadius &&
                    radius <= segment.outerRadius &&
                    angleIsInside(angle, start: segment.startAngle.radians, end: segment.endAngle.radians)
            }
            .max { $0.depth < $1.depth }?
            .itemID
    }

    private static func appendSegments(
        for items: [DiskItem],
        parentBytes: Int64,
        depth: Int,
        start: Double,
        end: Double,
        innerRadius: CGFloat,
        ringThickness: CGFloat,
        maximumDepth: Int,
        into segments: inout [SunburstSegment]
    ) {
        guard depth < maximumDepth, parentBytes > 0, !items.isEmpty else {
            return
        }

        let totalSpan = end - start
        let visibleBytes = max(items.reduce(Int64(0)) { $0 + $1.byteCount }, parentBytes)

        // Items too narrow to read get merged into one wedge instead of
        // rendering as a comb of slivers. Items are size-sorted, so the tiny
        // ones form a contiguous run at the end of the ring.
        var visibleItems: [DiskItem] = []
        var mergedBytes: Int64 = 0
        var mergedCount = 0

        for item in items {
            let span = totalSpan * Double(item.byteCount) / Double(visibleBytes)
            if span < minimumSegmentSpan {
                mergedBytes += item.byteCount
                mergedCount += 1
            } else {
                visibleItems.append(item)
            }
        }

        if mergedCount == 1, let lastItem = items.last {
            visibleItems.append(lastItem)
            mergedBytes = 0
            mergedCount = 0
        }

        var cursor = start

        for item in visibleItems {
            let fraction = max(0.002, Double(item.byteCount) / Double(visibleBytes))
            let span = totalSpan * fraction
            let gap = min(0.006, span * 0.08)
            let segmentStart = cursor + gap
            let segmentEnd = cursor + span - gap

            if segmentEnd > segmentStart {
                let ringInner = innerRadius + CGFloat(depth) * ringThickness
                let ringOuter = ringInner + ringThickness * 0.94
                let midRadians = (segmentStart + segmentEnd) / 2
                let wheelFraction = (midRadians - startRadians) / totalSpanRadians

                segments.append(
                    SunburstSegment(
                        id: UUID(),
                        itemID: item.id,
                        name: item.name,
                        byteCount: item.byteCount,
                        depth: depth,
                        startAngle: .radians(segmentStart),
                        endAngle: .radians(segmentEnd),
                        innerRadius: ringInner,
                        outerRadius: ringOuter,
                        fraction: wheelFraction,
                        isAggregate: item.kind == .aggregate
                    )
                )

                if !item.children.isEmpty {
                    appendSegments(
                        for: item.sortedChildren,
                        parentBytes: max(item.childTotal, item.byteCount),
                        depth: depth + 1,
                        start: segmentStart,
                        end: segmentEnd,
                        innerRadius: innerRadius,
                        ringThickness: ringThickness,
                        maximumDepth: maximumDepth,
                        into: &segments
                    )
                }
            }

            cursor += span
        }

        if mergedCount >= 2, mergedBytes > 0 {
            let mergedSpan = totalSpan * Double(mergedBytes) / Double(visibleBytes)
            let gap = min(0.006, mergedSpan * 0.08)
            let segmentStart = cursor + gap
            let segmentEnd = min(cursor + mergedSpan, end) - gap

            if segmentEnd > segmentStart {
                let ringInner = innerRadius + CGFloat(depth) * ringThickness
                let midRadians = (segmentStart + segmentEnd) / 2

                segments.append(
                    SunburstSegment(
                        id: UUID(),
                        itemID: nil,
                        name: "\(mergedCount) smaller items",
                        byteCount: mergedBytes,
                        depth: depth,
                        startAngle: .radians(segmentStart),
                        endAngle: .radians(segmentEnd),
                        innerRadius: ringInner,
                        outerRadius: ringInner + ringThickness * 0.94,
                        fraction: (midRadians - startRadians) / totalSpanRadians,
                        isAggregate: true
                    )
                )
            }
        }
    }

    /// Segments narrower than this (in radians, ~0.8°) merge into one wedge.
    private static let minimumSegmentSpan = 0.014

    private static func normalizedAngle(_ angle: Double) -> Double {
        let twoPi = Double.pi * 2
        var value = angle.truncatingRemainder(dividingBy: twoPi)
        if value < 0 {
            value += twoPi
        }
        return value
    }

    private static func angleIsInside(_ angle: Double, start: Double, end: Double) -> Bool {
        let normalizedStart = normalizedAngle(start)
        let normalizedEnd = normalizedAngle(end)

        if normalizedStart <= normalizedEnd {
            return angle >= normalizedStart && angle <= normalizedEnd
        }

        return angle >= normalizedStart || angle <= normalizedEnd
    }
}

private struct SegmentCacheKey: Hashable {
    var rootID: UUID
    var width: Int
    var height: Int
    var byteCount: Int64
    var childTotal: Int64
    var childCount: Int

    init(root: DiskItem, size: CGSize) {
        rootID = root.id
        width = Int(size.width.rounded())
        height = Int(size.height.rounded())
        byteCount = root.byteCount
        childTotal = root.childTotal
        childCount = root.children.count
    }
}
