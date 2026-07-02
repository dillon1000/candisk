import CanDiskCore
import SwiftUI

struct SunburstMapView: View {
    let root: DiskItem
    let highlightedID: UUID?
    let highlightedItem: DiskItem?
    let contextItem: DiskItem
    let canContextItemCollectOrTrash: Bool
    let canDragHighlightedItem: Bool
    let canNavigateUp: Bool
    let onHighlight: (UUID?) -> Void
    let onSelect: (UUID) -> Void
    let onNavigateUp: () -> Void
    let onCollect: (DiskItem) -> Void
    let onRevealInFinder: (DiskItem) -> Void
    let onQuickLook: (DiskItem) -> Void
    let onCopyPath: (DiskItem) -> Void
    let onMoveToTrash: (DiskItem) -> Void

    @State private var hoverLocation: CGPoint?

    var body: some View {
        GeometryReader { geometry in
            let segments = SunburstLayout.segments(for: root, in: geometry.size)

            ZStack {
                Canvas(opaque: false, rendersAsynchronously: true) { context, size in
                    drawBackground(in: &context, size: size)
                    drawSegments(segments, in: &context, size: size)
                }

                CenterHub(
                    root: root,
                    highlightedItem: highlightedItem,
                    canNavigateUp: canNavigateUp,
                    onNavigateUp: onNavigateUp
                )
                .frame(
                    width: SunburstLayout.centerRadius(in: geometry.size) * 2,
                    height: SunburstLayout.centerRadius(in: geometry.size) * 2
                )

                if let hoverLocation, let hovered = hoveredSegment(segments) {
                    HoverTooltip(name: hovered.name, byteCount: hovered.byteCount)
                        .position(tooltipPosition(for: hoverLocation, in: geometry.size))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { value in
                        guard let id = SunburstLayout.hitTest(
                            location: value.location,
                            size: geometry.size,
                            segments: segments
                        ) else {
                            return
                        }

                        onSelect(id)
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverLocation = location
                    let id = SunburstLayout.hitTest(location: location, size: geometry.size, segments: segments)
                    if id != highlightedID {
                        onHighlight(id)
                    }
                case .ended:
                    hoverLocation = nil
                    onHighlight(nil)
                }
            }
            .contextMenu {
                DiskItemContextMenu(
                    item: contextItem,
                    canCollectOrTrash: canContextItemCollectOrTrash,
                    onCollect: { onCollect(contextItem) },
                    onRevealInFinder: { onRevealInFinder(contextItem) },
                    onQuickLook: { onQuickLook(contextItem) },
                    onCopyPath: { onCopyPath(contextItem) },
                    onMoveToTrash: { onMoveToTrash(contextItem) }
                )
            }
            .onDrag {
                guard canDragHighlightedItem, let item = highlightedItem, let url = item.url else {
                    return NSItemProvider()
                }

                return NSItemProvider(object: url as NSURL)
            }
        }
    }

    private func hoveredSegment(_ segments: [SunburstSegment]) -> SunburstSegment? {
        guard let highlightedID else {
            return nil
        }

        return segments
            .filter { $0.itemID == highlightedID }
            .min { $0.depth < $1.depth }
    }

    private func tooltipPosition(for location: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(location.x + 14, 80), size.width - 80),
            y: max(location.y - 26, 20)
        )
    }

    private func drawBackground(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.42

        // Soft vignette behind the wheel so it appears to sit in a shallow well.
        let well = Path(ellipseIn: CGRect(
            x: center.x - radius * 1.06,
            y: center.y - radius * 1.06,
            width: radius * 2.12,
            height: radius * 2.12
        ))
        context.fill(
            well,
            with: .radialGradient(
                Gradient(colors: [Color.black.opacity(0.30), Color.black.opacity(0.05)]),
                center: center,
                startRadius: radius * 0.2,
                endRadius: radius * 1.06
            )
        )
    }

    private func drawSegments(_ segments: [SunburstSegment], in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var hovered: SunburstSegment?

        for segment in segments {
            if let itemID = segment.itemID, itemID == highlightedID {
                hovered = hovered.map { $0.depth < segment.depth ? $0 : segment } ?? segment
                continue
            }

            drawSegment(segment, center: center, isHighlighted: false, in: &context)
        }

        // The hovered segment pops out over its neighbours with a glow.
        if let hovered {
            context.drawLayer { layer in
                layer.addFilter(.shadow(
                    color: hovered.highlightColor.opacity(0.55),
                    radius: 9
                ))
                drawSegment(hovered, center: center, isHighlighted: true, in: &layer)
            }
        }

        // Labels go on top of everything so neighbouring fills never clip them.
        for segment in segments where !segment.isAggregate {
            drawLabel(
                for: segment,
                center: center,
                isHighlighted: segment.itemID == highlightedID,
                in: &context
            )
        }
    }

    /// Draws the segment's name along the arc, DaisyDisk-style, when the
    /// segment is wide enough for it to be legible. Text is kept upright by
    /// flipping it on the lower half of the wheel.
    private func drawLabel(
        for segment: SunburstSegment,
        center: CGPoint,
        isHighlighted: Bool,
        in context: inout GraphicsContext
    ) {
        let pop: CGFloat = isHighlighted ? 5 : 0
        let midRadius = (segment.innerRadius + segment.outerRadius) / 2 + pop / 2
        let arcLength = CGFloat(segment.angularWidth) * midRadius
        let thickness = segment.outerRadius - segment.innerRadius
        let available = arcLength - 14

        guard available >= 30, thickness >= 13 else {
            return
        }

        let text = fittedLabel(segment.name, available: available, in: context)
        guard var resolved = text else {
            return
        }

        resolved.shading = .color(Color.white.opacity(isHighlighted ? 1.0 : 0.88))

        let angle = Double(segment.midAngleRadians)
        var rotation = angle + .pi / 2
        let normalized = normalizedRotation(rotation)
        if normalized > .pi / 2 && normalized < 3 * .pi / 2 {
            rotation += .pi
        }

        let position = CGPoint(
            x: center.x + cos(angle) * midRadius,
            y: center.y + sin(angle) * midRadius
        )

        context.drawLayer { layer in
            layer.translateBy(x: position.x, y: position.y)
            layer.rotate(by: .radians(rotation))
            layer.addFilter(.shadow(color: Color.black.opacity(0.55), radius: 1.6))
            layer.draw(resolved, at: .zero, anchor: .center)
        }
    }

    private func fittedLabel(
        _ name: String,
        available: CGFloat,
        in context: GraphicsContext
    ) -> GraphicsContext.ResolvedText? {
        let bounds = CGSize(width: 800, height: 30)
        var resolved = context.resolve(labelText(name))
        if resolved.measure(in: bounds).width <= available {
            return resolved
        }

        var candidate = name
        while candidate.count > 3 {
            candidate = String(candidate.dropLast(candidate.count > 10 ? 2 : 1))
            resolved = context.resolve(labelText(candidate + "…"))
            if resolved.measure(in: bounds).width <= available {
                return resolved
            }
        }

        return nil
    }

    private func labelText(_ string: String) -> Text {
        Text(verbatim: string)
            .font(.system(size: 10.5, weight: .semibold))
    }

    private func normalizedRotation(_ rotation: Double) -> Double {
        let twoPi = Double.pi * 2
        var value = rotation.truncatingRemainder(dividingBy: twoPi)
        if value < 0 {
            value += twoPi
        }
        return value
    }

    private func drawSegment(
        _ segment: SunburstSegment,
        center: CGPoint,
        isHighlighted: Bool,
        in context: inout GraphicsContext
    ) {
        let pop: CGFloat = isHighlighted ? 5 : 0
        let path = sectorPath(segment: segment, center: center, expansion: pop)

        let outerColor = isHighlighted ? segment.highlightColor : segment.color
        let innerColor = isHighlighted ? segment.color : segment.innerColor

        context.fill(
            path,
            with: .radialGradient(
                Gradient(colors: [innerColor, outerColor]),
                center: center,
                startRadius: segment.innerRadius,
                endRadius: segment.outerRadius + pop
            )
        )

        context.stroke(
            path,
            with: .color(Color.black.opacity(isHighlighted ? 0.42 : 0.30)),
            lineWidth: isHighlighted ? 1.2 : 0.8
        )

        if isHighlighted {
            context.stroke(path, with: .color(Color.white.opacity(0.55)), lineWidth: 1)
        }
    }

    private func sectorPath(segment: SunburstSegment, center: CGPoint, expansion: CGFloat) -> Path {
        var path = Path()
        path.addArc(
            center: center,
            radius: segment.outerRadius + expansion,
            startAngle: segment.startAngle,
            endAngle: segment.endAngle,
            clockwise: false
        )
        path.addArc(
            center: center,
            radius: max(1, segment.innerRadius - (expansion > 0 ? 1 : 0)),
            startAngle: segment.endAngle,
            endAngle: segment.startAngle,
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

/// The wheel's hub: shows the size of whatever the cursor is over (or the
/// current root), and doubles as a "go up one level" button, DaisyDisk-style.
private struct CenterHub: View {
    let root: DiskItem
    let highlightedItem: DiskItem?
    let canNavigateUp: Bool
    let onNavigateUp: () -> Void

    @State private var isHovered = false

    private var displayedItem: DiskItem {
        highlightedItem ?? root
    }

    private var showsUpAffordance: Bool {
        isHovered && canNavigateUp && highlightedItem == nil
    }

    var body: some View {
        Button(action: onNavigateUp) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [DiskColorPalette.hubTop, DiskColorPalette.hubBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        Circle()
                            .stroke(Color.white.opacity(showsUpAffordance ? 0.22 : 0.10), lineWidth: 1)
                    }
                    .shadow(color: Color.black.opacity(0.45), radius: 10, y: 3)

                if showsUpAffordance {
                    VStack(spacing: 3) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(DiskColorPalette.textPrimary)

                        Text("Up")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DiskColorPalette.textSecondary)
                    }
                } else {
                    HubReadout(item: displayedItem, isPreview: highlightedItem != nil)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!canNavigateUp)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .help(canNavigateUp ? "Go up one level" : displayedItem.displaySize)
        .accessibilityLabel(canNavigateUp ? "Go up one level" : displayedItem.name)
        .accessibilityValue(displayedItem.displaySize)
    }
}

private struct HubReadout: View {
    let item: DiskItem
    let isPreview: Bool

    private var sizeValue: String {
        item.displaySize.components(separatedBy: " ").first ?? item.displaySize
    }

    private var sizeUnit: String {
        item.displaySize.components(separatedBy: " ").dropFirst().joined(separator: " ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(sizeValue)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(DiskColorPalette.textPrimary)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())

            Text(sizeUnit)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(DiskColorPalette.textSecondary)

            if isPreview {
                Text(item.name)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textMuted)
                    .lineLimit(1)
                    .padding(.top, 3)
                    .padding(.horizontal, 8)
            }
        }
        .multilineTextAlignment(.center)
        .animation(.easeOut(duration: 0.12), value: item.id)
    }
}

private struct HoverTooltip: View {
    let name: String
    let byteCount: Int64

    var body: some View {
        HStack(spacing: 7) {
            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiskColorPalette.textPrimary)
                .lineLimit(1)

            Text(ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DiskColorPalette.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(Color(red: 0.09, green: 0.10, blue: 0.125).opacity(0.94))
                .overlay {
                    Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.4), radius: 6, y: 2)
        }
        .fixedSize()
    }
}
