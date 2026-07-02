import AppKit
@preconcurrency import Quartz

final class QuickLookPreviewService: NSObject, QLPreviewPanelDataSource {
    @MainActor
    static let shared = QuickLookPreviewService()

    private var items: [NSURL] = []

    @MainActor
    func preview(urls: [URL]) {
        items = urls.map { $0 as NSURL }
        guard let panel = QLPreviewPanel.shared() else {
            return
        }

        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard items.indices.contains(index) else {
            return nil
        }

        return items[index]
    }
}
