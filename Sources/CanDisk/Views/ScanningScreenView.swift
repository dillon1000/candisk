import SwiftUI

struct ScanningScreenView: View {
    let store: DiskExplorerStore

    /// Keeps the authorization prompt mounted until the signature has
    /// finished drawing off, so the draw-off transition can play before
    /// the wheel fans out.
    @State private var showsAuthorizationPrompt: Bool
    @State private var isSignatureVisible = false

    init(store: DiskExplorerStore) {
        self.store = store
        _showsAuthorizationPrompt = State(initialValue: store.isAwaitingAdminAuthorization)
    }

    var body: some View {
        VStack(spacing: 26) {
            Spacer(minLength: 36)

            ZStack {
                if showsAuthorizationPrompt {
                    AdminAuthorizationPrompt(isSignatureVisible: isSignatureVisible)
                        .transition(.opacity)
                        .accessibilityLabel("Waiting for administrator approval")
                } else {
                    ScanningWheel(progressFraction: store.scanProgressFraction)
                        .overlay {
                            if let progress = store.scanProgress {
                                VStack(spacing: 0) {
                                    Text(ByteCountFormatter.string(fromByteCount: progress.discoveredBytes, countStyle: .file))
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(DiskColorPalette.textPrimary)
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                        .animation(.easeOut(duration: 0.2), value: progress.discoveredBytes)
                                }
                                .frame(width: 92)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                            }
                        }
                        .transition(.opacity)
                        .accessibilityLabel("Scanning in progress")
                        .accessibilityValue(progressAccessibilityValue)
                }
            }
            .frame(width: 248, height: 248)
            .onAppear {
                guard store.isAwaitingAdminAuthorization else {
                    return
                }

                showsAuthorizationPrompt = true
                // Insert the symbol a beat after the screen settles so the
                // draw-on transition runs rather than piggybacking on the
                // screen's own insertion.
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    withAnimation(.easeOut(duration: 0.4)) {
                        isSignatureVisible = true
                    }
                }
            }
            .onChange(of: store.isAwaitingAdminAuthorization) { _, awaiting in
                if awaiting {
                    showsAuthorizationPrompt = true
                    withAnimation(.easeOut(duration: 0.4)) {
                        isSignatureVisible = true
                    }
                } else {
                    withAnimation(.easeIn(duration: 0.45)) {
                        isSignatureVisible = false
                    }

                    // Let the draw-off finish, then hand over to the wheel.
                    Task {
                        try? await Task.sleep(for: .milliseconds(550))
                        withAnimation(.easeOut(duration: 0.25)) {
                            showsAuthorizationPrompt = false
                        }
                    }
                }
            }

            VStack(spacing: 7) {
                Text(store.scanTargetName ?? "Scanning")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(store.scanMessage ?? "Scanning")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }

            if let progress = store.scanProgress {
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        if let fraction = store.scanProgressFraction {
                            Text("\(Int(fraction * 100))%")
                                .foregroundStyle(DiskColorPalette.textPrimary)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: fraction))
                                .animation(.easeOut(duration: 0.2), value: Int(fraction * 100))

                            Text("·")
                                .foregroundStyle(DiskColorPalette.textMuted)
                        }

                        Text("\(progress.scannedItems.formatted()) items")
                            .foregroundStyle(DiskColorPalette.textSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(progress.scannedItems)))
                            .animation(.easeOut(duration: 0.09), value: progress.scannedItems)
                    }
                    .font(.system(size: 11, weight: .medium))

                    // Whole-line roll: each new file pushes the previous
                    // one out rather than morphing character by character.
                    ZStack {
                        Text(currentFileName(from: progress.currentPath))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DiskColorPalette.textMuted)
                            .truncationMode(.middle)
                            .id(progress.currentPath)
                            .transition(.push(from: .bottom))
                    }
                    .frame(width: 340, height: 15)
                    .clipped()
                    .animation(.easeOut(duration: 0.12), value: progress.currentPath)
                }
                .lineLimit(1)
            }

            Button(action: store.cancelScan) {
                Label("Cancel", systemImage: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(minWidth: 96)
            }
            .buttonStyle(ScanningCancelButtonStyle())
            .help("Cancel")

            Spacer(minLength: 74)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func currentFileName(from path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private var progressAccessibilityValue: String {
        if let fraction = store.scanProgressFraction {
            return "\(Int(fraction * 100)) percent"
        }

        if let progress = store.scanProgress {
            return "\(progress.scannedItems) items scanned"
        }

        return "In progress"
    }
}

/// Shown while macOS asks for administrator credentials: the `signature`
/// symbol draws itself on stroke by stroke, pulses while waiting, and draws
/// off once approval lands — then the wheel fans out in its place.
private struct AdminAuthorizationPrompt: View {
    let isSignatureVisible: Bool

    var body: some View {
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
                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.45), radius: 12, y: 4)
                .frame(width: 164, height: 164)

            if isSignatureVisible {
                signatureImage
                    .transition(Self.signatureTransition)
            }
        }
    }

    private var signatureImage: some View {
        Image(systemName: "signature")
            .font(.system(size: 54, weight: .medium))
            .foregroundStyle(DiskColorPalette.textPrimary)
            .symbolEffect(.pulse, options: .repeating)
    }

    private static var signatureTransition: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.88))
    }
}

/// A sunburst-in-miniature that spins while a scan runs: three concentric
/// rings of filled sector wedges — the same geometry as the real map —
/// rotating at different speeds while a shimmer travels around each ring.
/// A thin progress ring orbits the outside: when the scan total is known it
/// fills clockwise through the rainbow behind a glowing head; when it isn't,
/// the head becomes a comet circling the wheel.
private struct ScanningWheel: View {
    let progressFraction: Double?

    /// Reference for the fan-out entrance: rings unfold from the hub,
    /// inner first, each settling with a small overshoot.
    @State private var revealStart = Date()

    private struct Ring {
        let innerFraction: CGFloat
        let outerFraction: CGFloat
        let speed: Double
        /// Relative wedge widths; normalized so each ring closes exactly.
        let weights: [Double]
    }

    private static let rings: [Ring] = [
        Ring(
            innerFraction: 0.30,
            outerFraction: 0.52,
            speed: 0.055,
            weights: [3.2, 1.6, 2.4, 1.0, 1.8]
        ),
        Ring(
            innerFraction: 0.55,
            outerFraction: 0.74,
            speed: -0.038,
            weights: [1.4, 2.2, 1.0, 1.7, 1.2, 2.0, 1.5]
        ),
        Ring(
            innerFraction: 0.77,
            outerFraction: 0.93,
            speed: 0.026,
            weights: [1.0, 1.5, 0.8, 1.9, 1.1, 1.4, 0.9, 1.6, 1.2, 1.3]
        )
    ]

    /// Angular gap between wedges, as a fraction of the full circle.
    private static let wedgeGap = 0.010

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let elapsed = timeline.date.timeIntervalSince(revealStart)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxRadius = min(size.width, size.height) / 2
                let hubFraction: CGFloat = 0.24

                for (ringIndex, ring) in Self.rings.enumerated() {
                    // Fan-out: each ring grows from the hub to its resting
                    // radius, staggered outward, swirling slightly as it goes.
                    let reveal = Self.easeOutBack(
                        min(max((elapsed - Double(ringIndex) * 0.14) / 0.65, 0), 1)
                    )
                    guard reveal > 0 else {
                        continue
                    }

                    let rotation = time * ring.speed - (1 - reveal) * 0.12
                    let innerRadius = maxRadius * (hubFraction + (ring.innerFraction - hubFraction) * reveal)
                    let outerRadius = maxRadius * (hubFraction + (ring.outerFraction - hubFraction) * reveal)
                    let totalWeight = ring.weights.reduce(0, +)
                    let gapTotal = Self.wedgeGap * Double(ring.weights.count)
                    var cursor = rotation

                    for (index, weight) in ring.weights.enumerated() {
                        let span = (1 - gapTotal) * weight / totalWeight
                        let start = cursor
                        cursor += span + Self.wedgeGap

                        // Hue follows the wedge's current angular position so
                        // the rainbow stays fixed in space as wedges pass through.
                        let hueFraction = (start + span / 2).truncatingRemainder(dividingBy: 1)
                        let normalizedHue = hueFraction < 0 ? hueFraction + 1 : hueFraction
                        let color = DiskColorPalette.sectorColor(
                            fraction: normalizedHue,
                            depth: ringIndex,
                            isAggregate: false
                        )
                        let innerColor = DiskColorPalette.sectorInnerColor(
                            fraction: normalizedHue,
                            depth: ringIndex,
                            isAggregate: false
                        )

                        // Shimmer travels around each ring, offset per wedge.
                        let shimmer = 0.62 + 0.38 * sin(time * 2.2 - Double(index) * 0.9 - Double(ringIndex) * 1.3)

                        var path = Path()
                        path.addArc(
                            center: center,
                            radius: outerRadius,
                            startAngle: .radians(start * 2 * .pi),
                            endAngle: .radians((start + span) * 2 * .pi),
                            clockwise: false
                        )
                        path.addArc(
                            center: center,
                            radius: innerRadius,
                            startAngle: .radians((start + span) * 2 * .pi),
                            endAngle: .radians(start * 2 * .pi),
                            clockwise: true
                        )
                        path.closeSubpath()

                        context.opacity = shimmer * min(1, reveal * 1.4)
                        context.fill(
                            path,
                            with: .radialGradient(
                                Gradient(colors: [innerColor, color]),
                                center: center,
                                startRadius: innerRadius,
                                endRadius: outerRadius
                            )
                        )
                        context.opacity = 1
                        context.stroke(path, with: .color(Color.black.opacity(0.25)), lineWidth: 0.8)
                    }
                }

                // The progress ring joins once the outermost ring has landed.
                let ringReveal = min(max((elapsed - 0.75) / 0.35, 0), 1)
                if ringReveal > 0 {
                    context.opacity = ringReveal
                    drawProgressRing(in: &context, center: center, maxRadius: maxRadius, time: time)
                    context.opacity = 1
                }

                // Hub matching the results screen's center.
                let hubRadius = maxRadius * 0.24
                let hub = Path(ellipseIn: CGRect(
                    x: center.x - hubRadius,
                    y: center.y - hubRadius,
                    width: hubRadius * 2,
                    height: hubRadius * 2
                ))
                context.fill(
                    hub,
                    with: .linearGradient(
                        Gradient(colors: [DiskColorPalette.hubTop, DiskColorPalette.hubBottom]),
                        startPoint: CGPoint(x: center.x, y: center.y - hubRadius),
                        endPoint: CGPoint(x: center.x, y: center.y + hubRadius)
                    )
                )
                context.stroke(hub, with: .color(Color.white.opacity(0.10)), lineWidth: 1)
            }
        }
    }

    /// Ease-out with a small overshoot, so each ring lands with a settle
    /// rather than a hard stop.
    private static func easeOutBack(_ t: Double) -> Double {
        guard t > 0 else { return 0 }
        guard t < 1 else { return 1 }

        let c1 = 1.30158
        let c3 = c1 + 1
        let shifted = t - 1
        return 1 + c3 * shifted * shifted * shifted + c1 * shifted * shifted
    }

    /// The progress ring hugs the wheel's outer edge. Twelve o'clock is zero;
    /// the swept portion is painted in short arc steps so the stroke walks
    /// through the same rainbow the wheel uses.
    private func drawProgressRing(
        in context: inout GraphicsContext,
        center: CGPoint,
        maxRadius: CGFloat,
        time: Double
    ) {
        let radius = maxRadius * 0.985
        let lineWidth: CGFloat = 3
        let top = -Double.pi / 2

        // Faint track so the remaining portion reads as "still to do".
        let track = Path(ellipseIn: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
        context.stroke(track, with: .color(Color.white.opacity(0.06)), lineWidth: lineWidth)

        let headFraction: Double
        let tailFraction: Double

        if let progressFraction {
            headFraction = min(max(progressFraction, 0), 1)
            tailFraction = 0
        } else {
            // Indeterminate: a comet orbiting once every ~2.2 seconds.
            headFraction = (time * 0.45).truncatingRemainder(dividingBy: 1)
            tailFraction = headFraction - 0.20
        }

        let steps = 72
        for step in 0..<steps {
            let f0 = tailFraction + (headFraction - tailFraction) * Double(step) / Double(steps)
            let f1 = tailFraction + (headFraction - tailFraction) * Double(step + 1) / Double(steps)
            guard f1 > f0 else {
                continue
            }

            let hue = f0 < 0 ? f0 + 1 : f0
            var opacity = 0.92
            if progressFraction == nil {
                // Comet tail fades out behind the head.
                opacity = 0.92 * Double(step) / Double(steps)
            }

            var arc = Path()
            arc.addArc(
                center: center,
                radius: radius,
                startAngle: .radians(top + f0 * 2 * .pi),
                // Slight overlap so the steps join without seams.
                endAngle: .radians(top + f1 * 2 * .pi + 0.004),
                clockwise: false
            )
            context.stroke(
                arc,
                with: .color(
                    DiskColorPalette
                        .sectorColor(fraction: hue, depth: 0, isAggregate: false)
                        .opacity(opacity)
                ),
                lineWidth: lineWidth
            )
        }

        // Glowing head that breathes, so the ring reads as alive even when
        // progress advances slowly.
        let headAngle = top + headFraction * 2 * .pi
        let pulse = 1 + 0.18 * sin(time * 3.4)
        let headRadius = 3.4 * pulse
        let headHue = headFraction < 0 ? headFraction + 1 : headFraction
        let headColor = DiskColorPalette.sectorHighlightColor(fraction: headHue, depth: 0, isAggregate: false)
        let headCenter = CGPoint(
            x: center.x + cos(headAngle) * radius,
            y: center.y + sin(headAngle) * radius
        )
        let head = Path(ellipseIn: CGRect(
            x: headCenter.x - headRadius,
            y: headCenter.y - headRadius,
            width: headRadius * 2,
            height: headRadius * 2
        ))

        context.drawLayer { layer in
            layer.addFilter(.shadow(color: headColor.opacity(0.85), radius: 6))
            layer.fill(head, with: .color(Color.white.opacity(0.95)))
        }
    }
}

private struct ScanningCancelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(DiskColorPalette.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(configuration.isPressed ? Color.white.opacity(0.12) : Color.white.opacity(0.045))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    }
            }
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
