import CanDiskCore
import SwiftUI
import UniformTypeIdentifiers

extension Animation {
    /// Shared spring used for drill-down / drill-up zooms across the app.
    static let zoomTransition = Animation.spring(response: 0.42, dampingFraction: 0.86)
}

struct DiskMapWindow: View {
    @State private var store = DiskExplorerStore()

    private enum Screen {
        case scanning
        case results
        case home
    }

    private var screen: Screen {
        if store.isScanning {
            return .scanning
        }

        if store.selectedNode != nil {
            return .results
        }

        return .home
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [DiskColorPalette.windowBackgroundTop, DiskColorPalette.windowBackgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                DiskTopBar(store: store)

                ZStack {
                    switch screen {
                    case .scanning:
                        ScanningScreenView(store: store)
                            .transition(.opacity)
                    case .results:
                        if let selectedNode = store.selectedNode {
                            ScanResultsView(store: store, selectedNode: selectedNode)
                                .transition(.opacity.combined(with: .scale(scale: 1.04)))
                        }
                    case .home:
                        HomeScreenView(store: store)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.3), value: screen)
            }

            if store.hasScan, !store.isScanning {
                CollectorTrayView(store: store)
                    .padding(.leading, 20)
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .fileImporter(
            isPresented: $store.isImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false,
            onCompletion: store.scanPickedURLs
        )
        .fileDialogMessage("Select a disk or folder to scan.")
        .fileDialogConfirmationLabel("Scan")
    }
}

private struct ScanResultsView: View {
    @FocusState private var isMapFocused: Bool

    let store: DiskExplorerStore
    let selectedNode: DiskItem

    /// Drilling in: the old wheel grows and fades while the new one expands
    /// from where its ring segment was. Drilling out mirrors it.
    private var wheelTransition: AnyTransition {
        switch store.navigationDirection {
        case .drillDown:
            .asymmetric(
                insertion: .scale(scale: 0.45).combined(with: .opacity),
                removal: .scale(scale: 1.7).combined(with: .opacity)
            )
        case .drillUp:
            .asymmetric(
                insertion: .scale(scale: 1.7).combined(with: .opacity),
                removal: .scale(scale: 0.45).combined(with: .opacity)
            )
        }
    }

    var body: some View {
        let contextItem = store.highlightedItem ?? selectedNode

        GeometryReader { geometry in
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 0) {
                    ZStack {
                        SunburstMapView(
                            root: selectedNode,
                            highlightedID: store.highlightedID,
                            highlightedItem: store.highlightedItem,
                            contextItem: contextItem,
                            canContextItemCollectOrTrash: store.canCollectOrTrash(contextItem),
                            canDragHighlightedItem: store.highlightedItem.map { store.canCollectOrTrash($0) } ?? false,
                            canNavigateUp: store.canNavigateBack,
                            onHighlight: { store.highlightedID = $0 },
                            onSelect: store.select,
                            onNavigateUp: store.navigateBack,
                            onCollect: { store.collect(item: $0) },
                            onRevealInFinder: { store.revealInFinder($0) },
                            onQuickLook: { store.quickLook($0) },
                            onCopyPath: { store.copyPath($0) },
                            onMoveToTrash: { store.moveToTrash($0) }
                        )
                        .id(selectedNode.id)
                        .transition(wheelTransition)
                    }
                    .frame(height: max(440, geometry.size.height - 58))
                    .accessibilityLabel("Disk usage map for \(selectedNode.name)")
                    .accessibilityValue(selectedNode.displaySize)

                    PathReadout(item: store.highlightedItem ?? selectedNode)
                        .frame(height: 26)
                        .padding(.bottom, 4)
                }
                .frame(width: max(520, geometry.size.width - 396))

                LegendPanelView(store: store, selectedNode: selectedNode)
                    .frame(width: 330)
                    .frame(maxHeight: .infinity)
                    .padding(.top, 14)
                    .padding(.bottom, 16)
                    .padding(.trailing, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .focusable()
            .focused($isMapFocused)
            .onAppear {
                isMapFocused = true
            }
            .onKeyPress(.space) {
                store.quickLook(store.highlightedItem ?? selectedNode)
                return .handled
            }
        }
    }
}

/// Full path of whatever the cursor is over — or a usage hint when idle —
/// mirroring DaisyDisk's bottom status strip.
private struct PathReadout: View {
    let item: DiskItem

    private var displayPath: String? {
        guard let path = item.url?.path else {
            return nil
        }

        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }

        return path
    }

    var body: some View {
        Group {
            if let displayPath {
                Text(displayPath)
                    .foregroundStyle(DiskColorPalette.textMuted)
                    .truncationMode(.middle)
            } else {
                Text("Click a segment to zoom in · Click the center to go back up")
                    .foregroundStyle(DiskColorPalette.textMuted.opacity(0.7))
            }
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .frame(maxWidth: 560)
        .animation(.easeOut(duration: 0.1), value: item.id)
    }
}
