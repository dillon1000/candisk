import CanDiskCore
import SwiftUI

struct DiskTopBar: View {
    let store: DiskExplorerStore

    var body: some View {
        HStack(spacing: 14) {
            TrafficLightSpacer()

            HStack(spacing: 8) {
                Button(action: store.navigateBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .medium))
                }
                .buttonStyle(ChromeIconButtonStyle())
                .disabled(!store.canNavigateBack)
                .help("Back")

                Button(action: {}) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 18, weight: .medium))
                }
                .buttonStyle(ChromeIconButtonStyle())
                .disabled(true)
                .help("Forward")
            }

            BreadcrumbBar(path: store.selectedPath, selectedAction: store.selectPathPrefix)

            Spacer(minLength: 20)

            if store.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .tint(DiskColorPalette.textSecondary)

                Button(action: store.cancelScan) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(ChromeIconButtonStyle())
                .help("Cancel scan")
            }

            Button(action: store.scanLocalDisk) {
                Image(systemName: "externaldrive")
            }
            .buttonStyle(ChromeIconButtonStyle(isProminent: true))
            .help("Scan local disk")

            Button(action: store.scanLocalDiskAsAdministrator) {
                Image(systemName: "lock.shield")
            }
            .buttonStyle(ChromeIconButtonStyle(isProminent: true))
            .help("Scan local disk as administrator")

            Button(action: store.openFullDiskAccessSettings) {
                Image(systemName: "hand.raised")
            }
            .buttonStyle(ChromeIconButtonStyle())
            .help("Open Full Disk Access settings")

            Button(action: store.showImporter) {
                Image(systemName: "folder")
            }
            .buttonStyle(ChromeIconButtonStyle(isProminent: true))
            .help("Scan folder")
        }
        .padding(.leading, 22)
        .padding(.trailing, 18)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

private struct TrafficLightSpacer: View {
    var body: some View {
        Color.clear
            .frame(width: 86, height: 12)
        .accessibilityHidden(true)
    }
}

private struct BreadcrumbBar: View {
    let path: [DiskItem]
    let selectedAction: (UUID) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(path.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DiskColorPalette.textMuted)
                        .accessibilityHidden(true)
                }

                BreadcrumbSegment(
                    item: item,
                    isSelected: index == path.count - 1,
                    action: { selectedAction(item.id) }
                )
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .lineLimit(1)
    }
}

private struct BreadcrumbSegment: View {
    let item: DiskItem
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(item.name)
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(
                    isSelected
                        ? DiskColorPalette.textPrimary
                        : (isHovered ? DiskColorPalette.textPrimary : DiskColorPalette.textSecondary)
                )
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background {
                    Capsule()
                        .fill(
                            isSelected
                                ? Color.white.opacity(0.10)
                                : Color.white.opacity(isHovered ? 0.07 : 0.0)
                        )
                        .overlay {
                            Capsule().stroke(
                                Color.white.opacity(isSelected ? 0.12 : (isHovered ? 0.08 : 0.0)),
                                lineWidth: 1
                            )
                        }
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(item.name)
    }
}

private struct ChromeIconButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isProminent ? DiskColorPalette.textPrimary : DiskColorPalette.textSecondary)
            .frame(width: 30, height: 28)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? Color.white.opacity(0.12) : Color.white.opacity(isProminent ? 0.08 : 0.0))
            }
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}
