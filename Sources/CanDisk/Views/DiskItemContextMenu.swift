import CanDiskCore
import SwiftUI

struct DiskItemContextMenu: View {
    let item: DiskItem
    let canCollectOrTrash: Bool
    let onCollect: () -> Void
    let onRevealInFinder: () -> Void
    let onQuickLook: () -> Void
    let onCopyPath: () -> Void
    let onMoveToTrash: () -> Void

    var body: some View {
        if item.url == nil {
            Button(action: {}) {
                Label("No Finder Item", systemImage: "nosign")
            }
            .disabled(true)
        } else {
            Button(action: onRevealInFinder) {
                Label("Reveal in Finder", systemImage: "folder")
            }

            Button(action: onQuickLook) {
                Label("Quick Look", systemImage: "eye")
            }

            Button(action: onCopyPath) {
                Label("Copy Path", systemImage: "doc.on.doc")
            }

            if canCollectOrTrash {
                Divider()

                Button(action: onCollect) {
                    Label("Collect", systemImage: "tray.and.arrow.down")
                }

                Button(role: .destructive, action: onMoveToTrash) {
                    Label("Move to Trash", systemImage: "trash")
                }
            }
        }
    }
}
