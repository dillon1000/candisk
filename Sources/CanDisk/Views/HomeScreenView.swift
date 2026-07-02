import SwiftUI

struct HomeScreenView: View {
    let store: DiskExplorerStore
    @State private var hasAppeared = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 36)

            VStack(spacing: 6) {
                Text("Select a disk to scan")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textPrimary)

                if let scanMessage = store.scanMessage {
                    Text(scanMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiskColorPalette.textMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.bottom, 30)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if store.volumes.isEmpty {
                        LoadingVolumesRow()
                    }

                    ForEach(store.volumes) { volume in
                        DiskRow(
                            volume: volume,
                            scanAction: { store.scan(volume: volume) },
                            adminScanAction: { store.scanAsAdministrator(volume: volume) }
                        )
                    }

                    HStack(spacing: 10) {
                        SecondaryActionButton(
                            title: "Scan Folder…",
                            systemImage: "folder",
                            action: store.showImporter
                        )

                        SecondaryActionButton(
                            title: "Grant Full Disk Access",
                            systemImage: "hand.raised",
                            action: store.openFullDiskAccessSettings
                        )
                    }
                    .padding(.top, 4)
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: 580)

            Spacer(minLength: 46)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: hasAppeared ? 0 : 10)
        .task {
            await store.refreshVolumes()
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.35)) {
                hasAppeared = true
            }
        }
    }
}

private struct LoadingVolumesRow: View {
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
                .tint(DiskColorPalette.textMuted)

            Text("Looking for disks…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DiskColorPalette.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

private struct DiskRow: View {
    let volume: DiskVolume
    let scanAction: () -> Void
    let adminScanAction: () -> Void

    @State private var isHovered = false

    private var iconName: String {
        if volume.isRemovable || volume.isEjectable {
            return "externaldrive"
        }

        return "internaldrive"
    }

    private var capacitySummary: String {
        "\(volume.displayAvailableCapacity) of \(volume.displayCapacity)"
    }

    var body: some View {
        Button(action: scanAction) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(
                            AngularGradient(
                                gradient: DiskColorPalette.rainbowGradient,
                                center: .center,
                                angle: .degrees(-90)
                            ),
                            lineWidth: 2.5
                        )
                        .opacity(isHovered ? 0.95 : 0.55)
                        .frame(width: 52, height: 52)

                    Image(systemName: iconName)
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(DiskColorPalette.textPrimary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(volume.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(DiskColorPalette.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 10)

                        Text(capacitySummary)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DiskColorPalette.textMuted)
                            .monospacedDigit()
                            .lineLimit(1)
                    }

                    CapacityBar(usedFraction: volume.usedFraction)

                    Text(volume.detailText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DiskColorPalette.textMuted.opacity(0.85))
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Text("Scan")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiskColorPalette.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background {
                            Capsule()
                                .fill(Color.white.opacity(isHovered ? 0.16 : 0.09))
                                .overlay {
                                    Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1)
                                }
                        }

                    Button(action: adminScanAction) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(DiskColorPalette.textSecondary)
                            .frame(width: 32, height: 30)
                            .background {
                                Capsule().fill(Color.white.opacity(0.06))
                            }
                    }
                    .buttonStyle(.plain)
                    .help("Scan \(volume.name) as administrator")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white.opacity(isHovered ? 0.065 : 0.04))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.white.opacity(isHovered ? 0.14 : 0.08), lineWidth: 1)
                    }
                    .shadow(color: Color.black.opacity(isHovered ? 0.30 : 0.16), radius: 12, y: 5)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .help("Scan \(volume.name)")
    }
}

private struct CapacityBar: View {
    let usedFraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.black.opacity(0.35))

                Capsule()
                    .fill(
                        LinearGradient(
                            gradient: DiskColorPalette.rainbowGradient,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, geometry.size.width * usedFraction))
            }
        }
        .frame(height: 7)
        .accessibilityLabel("Disk usage")
        .accessibilityValue("\(Int(usedFraction * 100)) percent used")
    }
}

private struct SecondaryActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isHovered ? DiskColorPalette.textPrimary : DiskColorPalette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white.opacity(isHovered ? 0.07 : 0.035))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        }
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .help(title)
    }
}
