import CanDiskCore
import SwiftUI

struct LegendPanelView: View {
    let store: DiskExplorerStore
    let selectedNode: DiskItem

    private var parentBytes: Int64 {
        max(selectedNode.childTotal, selectedNode.byteCount)
    }

    var body: some View {
        let colors = SunburstLayout.legendColors(for: selectedNode)
        let largestByteCount = store.largestChildren.first?.byteCount ?? 1

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(selectedNode.name)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DiskColorPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(selectedNode.displaySize)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DiskColorPalette.textSecondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    Text("· \(selectedNode.sortedChildren.count) items")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiskColorPalette.textMuted)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .animation(.easeOut(duration: 0.2), value: selectedNode.id)

            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 14)

            VStack(spacing: 2) {
                ForEach(store.largestChildren) { item in
                    LegendRow(
                        item: item,
                        color: colors[item.id] ?? DiskColorPalette.inactive,
                        shareOfLargest: Double(item.byteCount) / Double(max(largestByteCount, 1)),
                        percentOfParent: Double(item.byteCount) / Double(max(parentBytes, 1)),
                        isHighlighted: store.highlightedID == item.id,
                        canCollectOrTrash: store.canCollectOrTrash(item),
                        onHover: { hovering in
                            if hovering {
                                store.highlightedID = item.id
                            } else if store.highlightedID == item.id {
                                store.highlightedID = nil
                            }
                        },
                        onCollect: { store.collect(item: item) },
                        onRevealInFinder: { store.revealInFinder(item) },
                        onQuickLook: { store.quickLook(item) },
                        onCopyPath: { store.copyPath(item) },
                        onMoveToTrash: { store.moveToTrash(item) },
                        action: { store.select(item.id) }
                    )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)

            Spacer(minLength: 0)

            if let scanMessage = store.scanMessage {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)
                    .padding(.horizontal, 14)

                Text(scanMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textMuted)
                    .lineLimit(2)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.035))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.07), lineWidth: 1)
                }
        }
    }
}

private struct LegendRow: View {
    let item: DiskItem
    let color: Color
    let shareOfLargest: Double
    let percentOfParent: Double
    let isHighlighted: Bool
    let canCollectOrTrash: Bool
    let onHover: (Bool) -> Void
    let onCollect: () -> Void
    let onRevealInFinder: () -> Void
    let onQuickLook: () -> Void
    let onCopyPath: () -> Void
    let onMoveToTrash: () -> Void
    let action: () -> Void

    private var isAggregate: Bool {
        item.kind == .aggregate
    }

    private var percentText: String {
        percentOfParent >= 0.01
            ? "\(Int((percentOfParent * 100).rounded()))%"
            : "<1%"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.75), color],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(width: 12, height: 12)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3.5)
                            .stroke(Color.white.opacity(isHighlighted ? 0.5 : 0.18), lineWidth: 1)
                    }

                Text(item.name)
                    .font(.system(size: 13.5, weight: isHighlighted ? .semibold : .regular))
                    .foregroundStyle(
                        isAggregate
                            ? DiskColorPalette.textMuted
                            : (isHighlighted ? DiskColorPalette.textPrimary : DiskColorPalette.textSecondary)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Spacer(minLength: 8)

                Text(percentText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DiskColorPalette.textMuted)
                    .monospacedDigit()

                Text(item.displaySize)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(isAggregate ? DiskColorPalette.textMuted : DiskColorPalette.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: 62, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DiskColorPalette.textMuted.opacity(isHighlighted ? 1 : 0.45))
                    .opacity(item.isLeaf ? 0 : 1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isHighlighted ? Color.white.opacity(0.07) : .clear)

                    // Proportional usage bar behind each row, sized against
                    // the largest sibling.
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 7)
                            .fill(color.opacity(isHighlighted ? 0.16 : 0.08))
                            .frame(width: max(8, geometry.size.width * shareOfLargest))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .contextMenu {
            DiskItemContextMenu(
                item: item,
                canCollectOrTrash: canCollectOrTrash,
                onCollect: onCollect,
                onRevealInFinder: onRevealInFinder,
                onQuickLook: onQuickLook,
                onCopyPath: onCopyPath,
                onMoveToTrash: onMoveToTrash
            )
        }
        .onDrag {
            guard canCollectOrTrash, let url = item.url else {
                return NSItemProvider()
            }

            return NSItemProvider(object: url as NSURL)
        }
        .help("\(item.name), \(item.displaySize)")
        .animation(.easeOut(duration: 0.12), value: isHighlighted)
    }
}
