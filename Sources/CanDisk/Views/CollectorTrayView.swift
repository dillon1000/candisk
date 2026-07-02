import SwiftUI
import UniformTypeIdentifiers

struct CollectorTrayView: View {
    let store: DiskExplorerStore
    @State private var isDropTargeted = false
    @State private var isShowingTrashConfirmation = false

    var body: some View {
        HStack(spacing: 14) {
            CollectorIcon(isActive: isDropTargeted || !store.collectedItems.isEmpty)

            Text(store.collectedDisplayCount)
                .font(.system(size: 16, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(store.collectedItems.isEmpty ? DiskColorPalette.textMuted : DiskColorPalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            if !store.collectedItems.isEmpty {
                Button {
                    isShowingTrashConfirmation = true
                } label: {
                    Image(systemName: "trash.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(red: 0.95, green: 0.36, blue: 0.56))
                .help("Move collected files to Trash")

                Button(action: store.clearCollected) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(DiskColorPalette.textMuted)
                .help("Clear collected files")
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .confirmationDialog("Move Collected Items to Trash?", isPresented: $isShowingTrashConfirmation) {
            Button("Move to Trash", role: .destructive) {
                store.trashCollected()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(store.collectedItems.count) item\(store.collectedItems.count == 1 ? "" : "s") • \(store.collectedTotalDisplay) reclaimable")
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url = fileURL(from: item)
                guard let url else {
                    return
                }

                Task { @MainActor in
                    store.collect(urls: [url])
                }
            }
        }

        return true
    }
}

private nonisolated func fileURL(from item: NSSecureCoding?) -> URL? {
    if let url = item as? URL {
        return url
    }

    if let data = item as? Data {
        return URL(dataRepresentation: data, relativeTo: nil)
    }

    if let string = item as? String {
        return URL(string: string)
    }

    return nil
}

private struct CollectorIcon: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(DiskColorPalette.textMuted.opacity(isActive ? 0.82 : 0.46), lineWidth: 2)
                .frame(width: 54, height: 54)

            Circle()
                .stroke(DiskColorPalette.textMuted.opacity(isActive ? 0.72 : 0.34), lineWidth: 3)
                .frame(width: 42, height: 42)

            Circle()
                .fill(DiskColorPalette.textMuted.opacity(isActive ? 0.55 : 0.26))
                .frame(width: 27, height: 27)
        }
        .animation(.easeOut(duration: 0.18), value: isActive)
    }
}
