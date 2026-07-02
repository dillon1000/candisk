import AppKit
import CanDiskCore
import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class DiskExplorerStore {
    enum NavigationDirection {
        case drillDown
        case drillUp
    }

    var root: DiskItem? {
        didSet {
            rebuildIndexes()
        }
    }
    var navigationDirection: NavigationDirection = .drillDown
    var selectedPathIDs: [UUID]
    var highlightedID: UUID?
    var collectedItems: [CollectedItem]
    var isImporterPresented: Bool
    var isScanning: Bool
    var isAwaitingAdminAuthorization: Bool = false
    var scanMessage: String?
    var scanTargetName: String?
    var scanProgress: DiskScanner.Progress?
    var scanExpectedBytes: Int64?
    var scanProgressByteCap: Int64?
    var fullDiskAccessStatus: FullDiskAccessStatus
    var skippedItems: Int
    var volumes: [DiskVolume]

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var expansionTask: Task<Void, Never>?
    @ObservationIgnored private var nodeIndex: [UUID: DiskItem] = [:]
    @ObservationIgnored private var nodeURLIndex: [URL: DiskItem] = [:]

    init(root: DiskItem? = nil) {
        self.root = root
        self.selectedPathIDs = root.map { [$0.id] } ?? []
        self.highlightedID = nil
        self.collectedItems = []
        self.isImporterPresented = false
        self.isScanning = false
        self.scanMessage = nil
        self.scanTargetName = nil
        self.scanProgress = nil
        self.scanExpectedBytes = nil
        self.scanProgressByteCap = nil
        self.fullDiskAccessStatus = .unavailable
        self.skippedItems = 0
        self.volumes = []
        rebuildIndexes()
    }

    deinit {
        scanTask?.cancel()
        expansionTask?.cancel()
    }

    var hasScan: Bool {
        root != nil
    }

    var selectedNode: DiskItem? {
        guard let root else {
            return nil
        }

        return selectedPathIDs.last.flatMap { nodeIndex[$0] } ?? root
    }

    var selectedPath: [DiskItem] {
        guard root != nil else {
            return []
        }

        return selectedPathIDs.compactMap { nodeIndex[$0] }
    }

    var canNavigateBack: Bool {
        selectedPathIDs.count > 1
    }

    /// Fraction of the scan completed, when the target volume's used capacity
    /// is known up front. Nil means indeterminate (folder or admin scans).
    var scanProgressFraction: Double? {
        guard let scanExpectedBytes, scanExpectedBytes > 0, let scanProgress else {
            return nil
        }

        return min(Double(scanProgress.discoveredBytes) / Double(scanExpectedBytes), 1)
    }

    var highlightedItem: DiskItem? {
        guard let highlightedID, root != nil else {
            return nil
        }

        return nodeIndex[highlightedID]
    }

    var largestChildren: [DiskItem] {
        guard let selectedNode else {
            return []
        }

        return Array(selectedNode.sortedChildren.prefix(8))
    }

    var collectedDisplayCount: String {
        collectedItems.isEmpty
            ? "Drag and drop files here to collect them"
            : "\(collectedItems.count) collected • \(collectedTotalDisplay)"
    }

    var collectedURLs: [URL] {
        collectedItems.map(\.url)
    }

    var collectedTotalBytes: Int64 {
        collectedItems.reduce(Int64(0)) { total, item in
            total + (item.byteCount ?? 0)
        }
    }

    var collectedTotalDisplay: String {
        ByteCountFormatter.string(fromByteCount: collectedTotalBytes, countStyle: .file)
    }

    func showImporter() {
        isImporterPresented = true
    }

    func scanLocalDisk() {
        scan(volume: startupVolume ?? DiskVolume(name: "Macintosh HD", mountURL: URL(fileURLWithPath: "/")))
    }

    func scanLocalDiskAsAdministrator() {
        scanAsAdministrator(volume: startupVolume ?? DiskVolume(name: "Macintosh HD", mountURL: URL(fileURLWithPath: "/")))
    }

    func refreshVolumes() async {
        let service = DiskVolumeService()
        let fullDiskAccessService = FullDiskAccessService()
        let result = await Task.detached(priority: .utility) {
            service.mountedVolumes()
        }.value
        let accessStatus = await Task.detached(priority: .utility) {
            fullDiskAccessService.status()
        }.value

        volumes = result
        fullDiskAccessStatus = accessStatus
    }

    func scan(volume: DiskVolume) {
        scan(
            url: volume.mountURL,
            label: volume.name,
            expectedBytes: volume.usedCapacity,
            progressByteCap: volume.usedCapacity ?? volume.totalCapacity ?? volume.mediaSize
        )
    }

    func scanAsAdministrator(volume: DiskVolume) {
        scanTask?.cancel()
        expansionTask?.cancel()

        isScanning = true
        isAwaitingAdminAuthorization = true
        scanMessage = "Registering privileged helper"
        scanProgress = nil
        scanExpectedBytes = volume.usedCapacity
        scanProgressByteCap = volume.usedCapacity ?? volume.totalCapacity ?? volume.mediaSize
        scanTargetName = volume.name
        skippedItems = 0
        root = nil
        selectedPathIDs = []
        highlightedID = nil

        let scanner = AdminDiskScanner()
        let targetURL = volume.mountURL
        let targetName = volume.name
        scanTask = Task {
            do {
                try scanner.requestAuthorization()
                await MainActor.run {
                    isAwaitingAdminAuthorization = false
                    scanMessage = "Privileged helper active, scanning \(targetName)"
                }

                let result = try await scanner.scanAuthorized(url: targetURL, label: targetName) { progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.isScanning else {
                            return
                        }

                        self.scanProgress = progress.capped(at: self.scanProgressByteCap)
                    }
                }

                guard !Task.isCancelled else {
                    return
                }

                await MainActor.run {
                    root = result.root
                    selectedPathIDs = [result.root.id]
                    highlightedID = nil
                    skippedItems = result.skippedItems
                    isScanning = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = "Administrator scan complete"
                    Task {
                        await refreshVolumes()
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    isScanning = false
                    isAwaitingAdminAuthorization = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = "Administrator scan cancelled"
                }
            } catch {
                await MainActor.run {
                    isScanning = false
                    isAwaitingAdminAuthorization = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = error.localizedDescription
                }
            }
        }
    }

    func openFullDiskAccessSettings() {
        let fullDiskAccessService = FullDiskAccessService()
        fullDiskAccessStatus = fullDiskAccessService.status()
        if fullDiskAccessStatus.isGranted {
            scanMessage = "Full Disk Access is enabled for this launch"
            return
        }

        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        guard let url else {
            scanMessage = "Open System Settings > Privacy & Security > Full Disk Access"
            return
        }

        NSWorkspace.shared.open(url)
        scanMessage = "Grant Full Disk Access to \(fullDiskAccessService.accessTargetDescription()), then quit and reopen CanDisk"
    }

    func scanPickedURLs(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                return
            }

            scan(url: url)
        case .failure(let error):
            scanMessage = error.localizedDescription
        }
    }

    func scan(url: URL, label: String? = nil, expectedBytes: Int64? = nil, progressByteCap: Int64? = nil) {
        scanTask?.cancel()
        expansionTask?.cancel()

        isScanning = true
        let targetName = label ?? url.lastPathComponent.nilIfEmpty ?? url.path
        scanTargetName = targetName
        scanMessage = "Scanning \(targetName)"
        skippedItems = 0
        fullDiskAccessStatus = FullDiskAccessService().status()
        scanProgress = nil
        scanExpectedBytes = expectedBytes
        scanProgressByteCap = progressByteCap
        root = nil
        selectedPathIDs = []
        highlightedID = nil

        let shouldStopAccessing = url.startAccessingSecurityScopedResource()
        let scanner = DiskScanner()

        scanTask = Task {
            defer {
                if shouldStopAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let result = try await scanner.scan(url: url) { progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.isScanning else {
                            return
                        }

                        self.scanProgress = progress.capped(at: self.scanProgressByteCap)
                    }
                }
                guard !Task.isCancelled else {
                    return
                }

                await MainActor.run {
                    root = result.root
                    selectedPathIDs = [result.root.id]
                    highlightedID = nil
                    skippedItems = result.skippedItems
                    isScanning = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = scanCompletionMessage(skippedItems: result.skippedItems)
                    Task {
                        await refreshVolumes()
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    isScanning = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = "Scan cancelled"
                }
            } catch {
                await MainActor.run {
                    isScanning = false
                    scanTargetName = nil
                    scanProgress = nil
                    scanProgressByteCap = nil
                    scanMessage = error.localizedDescription
                }
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    func select(_ itemID: UUID) {
        guard let root else {
            return
        }

        guard let path = root.path(to: itemID) else {
            return
        }

        let newIDs = path.map(\.id)
        guard newIDs != selectedPathIDs else {
            return
        }

        navigationDirection = newIDs.count >= selectedPathIDs.count ? .drillDown : .drillUp
        highlightedID = nil
        withAnimation(.zoomTransition) {
            selectedPathIDs = newIDs
        }
        if let selected = path.last {
            expandScanBoundaryIfNeeded(selected)
        }
    }

    func selectPathPrefix(endingAt itemID: UUID) {
        guard let index = selectedPathIDs.firstIndex(of: itemID) else {
            return
        }

        guard index < selectedPathIDs.count - 1 else {
            return
        }

        navigationDirection = .drillUp
        highlightedID = nil
        withAnimation(.zoomTransition) {
            selectedPathIDs = Array(selectedPathIDs.prefix(through: index))
        }
        if let selected = selectedNode {
            expandScanBoundaryIfNeeded(selected)
        }
    }

    func navigateBack() {
        guard canNavigateBack else {
            return
        }

        navigationDirection = .drillUp
        highlightedID = nil
        withAnimation(.zoomTransition) {
            _ = selectedPathIDs.removeLast()
        }
        if let selected = selectedNode {
            expandScanBoundaryIfNeeded(selected)
        }
    }

    func collect(urls: [URL]) {
        collect(items: urls.map { url in
            CollectedItem(url: url, byteCount: estimatedByteCount(for: url))
        })
    }

    func collect(item: DiskItem) {
        guard canCollectOrTrash(item), let url = item.url else {
            return
        }

        collect(items: [CollectedItem(url: url, byteCount: item.byteCount)])
    }

    func canCollectOrTrash(_ item: DiskItem) -> Bool {
        guard let root else {
            return false
        }

        return item.id != root.id && item.kind != .aggregate && item.url != nil
    }

    func removeCollected(_ item: CollectedItem) {
        collectedItems.removeAll { $0.id == item.id }
    }

    func clearCollected() {
        collectedItems.removeAll()
    }

    func item(for id: UUID?) -> DiskItem? {
        guard let id else {
            return nil
        }

        return nodeIndex[id]
    }

    func revealInFinder(_ item: DiskItem) {
        guard let url = item.url else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func quickLook(_ item: DiskItem) {
        guard let url = item.url else {
            return
        }

        QuickLookPreviewService.shared.preview(urls: [url])
    }

    func copyPath(_ item: DiskItem) {
        guard let path = item.url?.path else {
            return
        }

        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.setString(path, forType: .string)
        scanMessage = "Copied path"
    }

    func moveToTrash(_ item: DiskItem) {
        guard canCollectOrTrash(item), let url = item.url else {
            return
        }

        Task {
            await recycle(urls: [url])
        }
    }

    func trashCollected() {
        let urls = collectedItems.map(\.url)
        guard !urls.isEmpty else {
            return
        }

        Task {
            await recycle(urls: urls)
        }
    }

    private func collect(items: [CollectedItem]) {
        let merged = collectedItems + items
        collectedItems = Dictionary(grouping: merged, by: \.id)
            .compactMap { _, values in
                values.max { lhs, rhs in
                    (lhs.byteCount ?? -1) < (rhs.byteCount ?? -1)
                }
            }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    private func recycle(urls: [URL]) async {
        do {
            let recycled = try await NSWorkspace.shared.recycle(urls)
            let removedURLs = Set(recycled.keys.map(\.standardizedFileURL))
            pruneRemovedURLs(removedURLs)
            collectedItems.removeAll { removedURLs.contains($0.url.standardizedFileURL) }
            scanMessage = removedURLs.isEmpty
                ? "No files moved to Trash"
                : "Moved \(removedURLs.count) item\(removedURLs.count == 1 ? "" : "s") to Trash"
        } catch {
            scanMessage = error.localizedDescription
        }
    }

    private func pruneRemovedURLs(_ removedURLs: Set<URL>) {
        guard let root else {
            return
        }

        let selectedID = selectedPathIDs.last
        self.root = root.removing(urls: removedURLs)

        if let selectedID, nodeIndex[selectedID] == nil, let root = self.root {
            selectedPathIDs = [root.id]
            highlightedID = nil
        }
    }

    private func estimatedByteCount(for url: URL) -> Int64? {
        if let node = nodeURLIndex[url.standardizedFileURL] {
            return node.byteCount
        }

        let values = try? url.resourceValues(forKeys: [
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey
        ])

        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
    }

    private func rebuildIndexes() {
        var newIndex: [UUID: DiskItem] = [:]
        var newURLIndex: [URL: DiskItem] = [:]
        root?.indexedByID(into: &newIndex, urlIndex: &newURLIndex)
        nodeIndex = newIndex
        nodeURLIndex = newURLIndex
    }

    private var startupVolume: DiskVolume? {
        volumes.first { $0.mountURL.standardizedFileURL.path == "/" }
    }

    private func expandScanBoundaryIfNeeded(_ item: DiskItem) {
        guard item.isScanBoundary, item.kind == .folder, let url = item.url else {
            return
        }

        expansionTask?.cancel()
        scanMessage = "Expanding \(item.name)"

        let targetID = item.id
        let targetName = item.name
        let targetKind = item.kind
        let scanner = DiskScanner()
        expansionTask = Task {
            do {
                let result = try await scanner.scan(url: url)
                guard !Task.isCancelled else {
                    return
                }

                await MainActor.run {
                    guard let root, nodeIndex[targetID] != nil else {
                        return
                    }

                    let expanded = DiskItem(
                        id: targetID,
                        name: targetName,
                        url: url,
                        byteCount: result.root.byteCount,
                        kind: targetKind,
                        children: result.root.children,
                        isScanBoundary: false
                    )
                    self.root = root.replacingNode(id: targetID, with: expanded)
                    skippedItems += result.skippedItems
                    scanMessage = scanCompletionMessage(skippedItems: skippedItems)
                }
            } catch is CancellationError {
                return
            } catch {
                await MainActor.run {
                    scanMessage = error.localizedDescription
                }
            }
        }
    }

    private func scanCompletionMessage(skippedItems: Int) -> String {
        guard skippedItems > 0 else {
            return "Scan complete"
        }

        switch fullDiskAccessStatus {
        case .granted:
            return "Scan complete, skipped \(skippedItems) unreadable items"
        case .denied:
            return "Scan complete, skipped \(skippedItems) protected items. Full Disk Access is not enabled for this launch."
        case .unavailable:
            return "Scan complete, skipped \(skippedItems) protected items"
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension DiskScanner.Progress {
    func capped(at byteCap: Int64?) -> DiskScanner.Progress {
        guard let byteCap, byteCap > 0 else {
            return self
        }

        return DiskScanner.Progress(
            scannedItems: scannedItems,
            discoveredBytes: min(discoveredBytes, byteCap),
            currentPath: currentPath
        )
    }
}
