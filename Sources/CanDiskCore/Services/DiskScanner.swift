import Foundation

public struct DiskScanner: Sendable {
    public struct Result: Codable, Sendable {
        public var root: DiskItem
        public var skippedItems: Int

        public init(root: DiskItem, skippedItems: Int) {
            self.root = root
            self.skippedItems = skippedItems
        }
    }

    public struct Progress: Codable, Sendable {
        public var scannedItems: Int
        public var discoveredBytes: Int64
        public var currentPath: String

        public init(scannedItems: Int, discoveredBytes: Int64, currentPath: String) {
            self.scannedItems = scannedItems
            self.discoveredBytes = discoveredBytes
            self.currentPath = currentPath
        }
    }

    private let options: ScanOptions
    private let metadataService: FileSystemMetadataService

    public init(options: ScanOptions = ScanOptions()) {
        self.options = options
        self.metadataService = FileSystemMetadataService()
    }

    init(options: ScanOptions, metadataService: FileSystemMetadataService) {
        self.options = options
        self.metadataService = metadataService
    }

    public func scan(url: URL, onProgress: (@Sendable (Progress) -> Void)? = nil) async throws -> Result {
        let context = ScanContext(onProgress: onProgress)
        let root = try await scanItem(url: url, depth: 0, context: context)
        return Result(root: root, skippedItems: await context.skippedItemCount)
    }

    private func scanItem(url: URL, depth: Int, context: ScanContext) async throws -> DiskItem {
        try Task.checkCancellation()

        let metadata = try metadataService.metadata(for: url)
        if depth == 0, let device = metadata.identity?.device {
            await context.setRootDeviceIfNeeded(device)
        }

        let name = displayName(for: url, metadata: metadata, depth: depth)
        let isDirectory = metadata.isDirectory
        let shouldCount = await context.shouldCount(metadata: metadata, options: options)
        let fileBytes = shouldCount ? metadata.allocatedByteCount : 0

        await context.recordProgress(bytes: isDirectory ? 0 : max(fileBytes, 0), path: url.path)

        guard isDirectory else {
            return DiskItem(
                name: name,
                url: url,
                byteCount: max(fileBytes, 0),
                kind: .file
            )
        }

        if depth > 0, await context.isOnRootFileSystem(metadata: metadata, options: options) == false {
            return DiskItem(name: name, url: url, byteCount: 0, kind: .folder)
        }

        if shouldCollapseDirectory(metadata: metadata, depth: depth) {
            let byteCount = try await measureDirectoryByteCount(url: url, context: context)
            return DiskItem(
                name: name,
                url: url,
                byteCount: max(fileBytes, byteCount),
                kind: metadata.isPackage ? .package : .folder
            )
        }

        if depth >= options.maximumDisplayDepth {
            let byteCount = options.measuresDepthLimitedDirectories
                ? try await measureDirectoryByteCount(url: url, context: context)
                : fileBytes
            return DiskItem(
                name: name,
                url: url,
                byteCount: max(fileBytes, byteCount),
                kind: .folder,
                isScanBoundary: true
            )
        }

        guard await context.enterDirectory(metadata: metadata) else {
            return DiskItem(name: name, url: url, byteCount: 0, kind: .folder)
        }

        let childURLs: [URL]
        do {
            childURLs = try metadataService.contentsOfDirectory(at: url)
        } catch {
            await context.incrementSkippedItems()
            return DiskItem(name: name, url: url, byteCount: max(fileBytes, 0), kind: .folder)
        }

        let children = try await scanChildren(childURLs, depth: depth + 1, context: context, parallel: depth == 0)

        let folderBytes = max(fileBytes, children.reduce(Int64(0)) { $0 + $1.byteCount })
        let compacted = compact(children: children.sortedBySizeDescending())

        return DiskItem(
            name: name,
            url: url,
            byteCount: folderBytes,
            kind: .folder,
            children: compacted
        )
    }

    private func scanChildren(_ childURLs: [URL], depth: Int, context: ScanContext, parallel: Bool) async throws -> [DiskItem] {
        if !parallel || childURLs.count < 2 {
            return try await scanChildrenSequentially(childURLs, depth: depth, context: context)
        }

        let maxConcurrentScans = min(6, childURLs.count)
        var iterator = childURLs.makeIterator()
        var children: [DiskItem] = []
        children.reserveCapacity(min(childURLs.count, options.maximumChildrenPerFolder))

        return try await withThrowingTaskGroup(of: DiskItem?.self, returning: [DiskItem].self) { group in
            for _ in 0..<maxConcurrentScans {
                guard let childURL = iterator.next() else {
                    break
                }

                addScanTask(for: childURL, depth: depth, context: context, to: &group)
            }

            while let child = try await group.next() {
                if let child {
                    children.append(child)
                }

                if let nextURL = iterator.next() {
                    addScanTask(for: nextURL, depth: depth, context: context, to: &group)
                }
            }

            return children
        }
    }

    private func scanChildrenSequentially(_ childURLs: [URL], depth: Int, context: ScanContext) async throws -> [DiskItem] {
        var children: [DiskItem] = []
        children.reserveCapacity(min(childURLs.count, options.maximumChildrenPerFolder))

        for childURL in childURLs {
            try Task.checkCancellation()

            do {
                let child = try await scanItem(url: childURL, depth: depth, context: context)
                if child.byteCount > 0 {
                    children.append(child)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                await context.incrementSkippedItems()
            }
        }

        return children
    }

    private func addScanTask(
        for childURL: URL,
        depth: Int,
        context: ScanContext,
        to group: inout ThrowingTaskGroup<DiskItem?, any Error>
    ) {
        group.addTask {
            do {
                let child = try await scanItem(url: childURL, depth: depth, context: context)
                return child.byteCount > 0 ? child : nil
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                await context.incrementSkippedItems()
                return nil
            }
        }
    }

    private func measureDirectoryByteCount(url: URL, context: ScanContext) async throws -> Int64 {
        try Task.checkCancellation()

        let metadata = try metadataService.metadata(for: url)
        guard await context.isOnRootFileSystem(metadata: metadata, options: options) else {
            return 0
        }

        let fileBytes = await context.shouldCount(metadata: metadata, options: options) ? metadata.allocatedByteCount : 0
        guard metadata.isDirectory else {
            await context.recordProgress(bytes: max(fileBytes, 0), path: url.path)
            return max(fileBytes, 0)
        }

        guard await context.enterDirectory(metadata: metadata) else {
            return 0
        }

        let childURLs: [URL]
        do {
            childURLs = try metadataService.contentsOfDirectory(at: url)
        } catch {
            await context.incrementSkippedItems()
            return max(fileBytes, 0)
        }

        var childBytes: Int64 = 0
        for childURL in childURLs {
            do {
                childBytes += try await measureDirectoryByteCount(url: childURL, context: context)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                await context.incrementSkippedItems()
            }
        }

        return max(fileBytes, childBytes)
    }

    private func compact(children: [DiskItem]) -> [DiskItem] {
        guard children.count > options.maximumChildrenPerFolder else {
            return compactSmallChildren(children)
        }

        let visible = Array(children.prefix(options.maximumChildrenPerFolder))
        let hidden = children.dropFirst(options.maximumChildrenPerFolder)
        let hiddenBytes = hidden.reduce(Int64(0)) { $0 + $1.byteCount }

        guard hiddenBytes > 0 else {
            return visible
        }

        return visible + [
            DiskItem(
                name: "smaller objects...",
                byteCount: hiddenBytes,
                kind: .aggregate
            )
        ]
    }

    private func compactSmallChildren(_ children: [DiskItem]) -> [DiskItem] {
        var visible: [DiskItem] = []
        var smallBytes = Int64(0)
        var smallCount = 0

        for child in children {
            if child.byteCount < options.minimumVisibleBytes && child.kind != .folder {
                smallBytes += child.byteCount
                smallCount += 1
            } else {
                visible.append(child)
            }
        }

        if smallBytes > 0 {
            visible.append(
                DiskItem(
                    name: smallCount == 1 ? "1 smaller object..." : "\(smallCount) smaller objects...",
                    byteCount: smallBytes,
                    kind: .aggregate
                )
            )
        }

        return visible.sortedBySizeDescending()
    }

    private func shouldCollapseDirectory(metadata: FileSystemMetadata, depth: Int) -> Bool {
        options.treatsPackagesAsSingleItems && depth > 0 && metadata.isPackage
    }

    private func displayName(for url: URL, metadata: FileSystemMetadata, depth: Int) -> String {
        if depth == 0, url.path == "/" {
            return "Macintosh HD"
        }

        return metadata.name ?? url.lastPathComponent.nilIfEmpty ?? url.path
    }
}

private actor ScanContext {
    private var rootDevice: Int32?
    private var countedHardLinks: Set<FileSystemIdentity> = []
    private var visitedDirectories: Set<FileSystemIdentity> = []
    private var skippedItems = 0
    private var onProgress: (@Sendable (DiskScanner.Progress) -> Void)?
    private var scannedItems = 0
    private var discoveredBytes: Int64 = 0
    private var lastReportTime = Date.distantPast

    init(onProgress: (@Sendable (DiskScanner.Progress) -> Void)?) {
        self.onProgress = onProgress
    }

    var skippedItemCount: Int {
        skippedItems
    }

    func setRootDeviceIfNeeded(_ device: Int32) {
        if rootDevice == nil {
            rootDevice = device
        }
    }

    func incrementSkippedItems() {
        skippedItems += 1
    }

    /// Accumulates totals for every visited item and reports them upstream,
    /// throttled so the UI isn't flooded on fast disks.
    func recordProgress(bytes: Int64, path: String) {
        scannedItems += 1
        discoveredBytes += bytes

        guard let onProgress else {
            return
        }

        let now = Date()
        guard now.timeIntervalSince(lastReportTime) >= 0.08 else {
            return
        }

        lastReportTime = now
        onProgress(DiskScanner.Progress(
            scannedItems: scannedItems,
            discoveredBytes: discoveredBytes,
            currentPath: path
        ))
    }

    func shouldCount(metadata: FileSystemMetadata, options: ScanOptions) -> Bool {
        guard isOnRootFileSystem(metadata: metadata, options: options) else {
            return false
        }

        guard metadata.linkCount > 1, let identity = metadata.identity, !metadata.isDirectory else {
            return true
        }

        return countedHardLinks.insert(identity).inserted
    }

    func enterDirectory(metadata: FileSystemMetadata) -> Bool {
        guard metadata.isDirectory, let identity = metadata.identity else {
            return true
        }

        return visitedDirectories.insert(identity).inserted
    }

    func isOnRootFileSystem(metadata: FileSystemMetadata, options: ScanOptions) -> Bool {
        guard options.staysOnInitialFileSystem, let rootDevice else {
            return true
        }

        return metadata.identity?.device == rootDevice
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
