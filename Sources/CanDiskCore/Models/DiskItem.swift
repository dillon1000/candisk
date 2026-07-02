import Foundation
import SwiftUI

public struct DiskItem: Identifiable, Hashable, Codable, Sendable {
    public enum ItemKind: String, Codable, Sendable {
        case folder
        case file
        case package
        case aggregate
    }

    public let id: UUID
    public var name: String
    public var url: URL?
    public var byteCount: Int64
    public var kind: ItemKind
    public var children: [DiskItem]
    public var isScanBoundary: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL? = nil,
        byteCount: Int64,
        kind: ItemKind,
        children: [DiskItem] = [],
        isScanBoundary: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.byteCount = byteCount
        self.kind = kind
        self.children = children.sortedBySizeDescending()
        self.isScanBoundary = isScanBoundary
    }

    public var isLeaf: Bool {
        children.isEmpty
    }

    public var displaySize: String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }

    public var childTotal: Int64 {
        children.reduce(Int64(0)) { $0 + $1.byteCount }
    }

    public var sortedChildren: [DiskItem] {
        children
    }

    public func node(for id: UUID) -> DiskItem? {
        if self.id == id {
            return self
        }

        for child in children {
            if let match = child.node(for: id) {
                return match
            }
        }

        return nil
    }

    public func path(to id: UUID) -> [DiskItem]? {
        if self.id == id {
            return [self]
        }

        for child in children {
            if var path = child.path(to: id) {
                path.insert(self, at: 0)
                return path
            }
        }

        return nil
    }

    public func replacingNode(id targetID: UUID, with replacement: DiskItem) -> DiskItem {
        if id == targetID {
            return replacement
        }

        return DiskItem(
            id: id,
            name: name,
            url: url,
            byteCount: byteCount,
            kind: kind,
            children: children.map { $0.replacingNode(id: targetID, with: replacement) },
            isScanBoundary: isScanBoundary
        )
    }

    public func removing(urls targetURLs: Set<URL>) -> DiskItem? {
        if let url, targetURLs.contains(url.standardizedFileURL) {
            return nil
        }

        let prunedChildren = children.compactMap { $0.removing(urls: targetURLs) }
        let childBytes = prunedChildren.reduce(Int64(0)) { $0 + $1.byteCount }

        return DiskItem(
            id: id,
            name: name,
            url: url,
            byteCount: max(byteCount - (childTotal - childBytes), childBytes),
            kind: kind,
            children: prunedChildren,
            isScanBoundary: isScanBoundary
        )
    }

    public func indexedByID(into index: inout [UUID: DiskItem], urlIndex: inout [URL: DiskItem]) {
        index[id] = self
        if let url {
            urlIndex[url.standardizedFileURL] = self
        }

        for child in children {
            child.indexedByID(into: &index, urlIndex: &urlIndex)
        }
    }

    public static var sample: DiskItem {
        let library = DiskItem.branch(
            "Library",
            gb: 19.7,
            children: [
                .branch("Developer", gb: 7.4, children: [
                    .branch("Xcode", gb: 2.9, children: [
                        .branch("Platforms", gb: 1.1, children: [
                            .leaf("iPhoneOS.platform", gb: 0.36),
                            .leaf("AppleTVOS.platform", gb: 0.18),
                            .leaf("WatchOS.platform", gb: 0.16),
                            .leaf("DriverKit.platform", gb: 0.11),
                            .leaf("Other", gb: 0.29, kind: .aggregate)
                        ]),
                        .branch("Toolchains", gb: 0.72, children: [
                            .leaf("Swift_6.3.xctoolchain", gb: 0.28),
                            .leaf("usr", gb: 0.18),
                            .leaf("SDKSettings", gb: 0.08),
                            .leaf("Other", gb: 0.18, kind: .aggregate)
                        ]),
                        .branch("SharedFrameworks", gb: 0.54, children: [
                            .leaf("DVTKit", gb: 0.16),
                            .leaf("SourceEditor", gb: 0.13),
                            .leaf("Previews", gb: 0.08),
                            .leaf("Other", gb: 0.17, kind: .aggregate)
                        ]),
                        .leaf("PlugIns", gb: 0.33),
                        .leaf("Other", gb: 0.21, kind: .aggregate)
                    ]),
                    .branch("CoreSimulator", gb: 2.3, children: [
                        .branch("Devices", gb: 1.4, children: [
                            .leaf("iPhone 16 Pro", gb: 0.36),
                            .leaf("iPad Pro", gb: 0.28),
                            .leaf("Apple Watch", gb: 0.18),
                            .leaf("Other", gb: 0.58, kind: .aggregate)
                        ]),
                        .branch("Profiles", gb: 0.52, children: [
                            .leaf("Runtimes", gb: 0.34),
                            .leaf("DeviceTypes", gb: 0.10),
                            .leaf("Other", gb: 0.08, kind: .aggregate)
                        ]),
                        .leaf("Caches", gb: 0.38)
                    ]),
                    .branch("DerivedData", gb: 1.2, children: [
                        .leaf("Build", gb: 0.45),
                        .leaf("Index.noindex", gb: 0.31),
                        .leaf("SourcePackages", gb: 0.23),
                        .leaf("Logs", gb: 0.08),
                        .leaf("Other", gb: 0.13, kind: .aggregate)
                    ]),
                    .branch("DeviceSupport", gb: 0.8, children: [
                        .leaf("iOS 26.0", gb: 0.32),
                        .leaf("iOS 25.5", gb: 0.21),
                        .leaf("Symbols", gb: 0.17),
                        .leaf("Other", gb: 0.10, kind: .aggregate)
                    ])
                ]),
                .branch("Application Support", gb: 4.8, children: [
                    .branch("MobileSync", gb: 1.7, children: [
                        .leaf("Backup", gb: 1.02),
                        .leaf("Snapshots", gb: 0.34),
                        .leaf("Manifests", gb: 0.12),
                        .leaf("Other", gb: 0.22, kind: .aggregate)
                    ]),
                    .branch("CloudKit", gb: 1.1, children: [
                        .leaf("Records", gb: 0.42),
                        .leaf("Assets", gb: 0.33),
                        .leaf("Zones", gb: 0.11),
                        .leaf("Other", gb: 0.24, kind: .aggregate)
                    ]),
                    .branch("Caches", gb: 0.9, children: [
                        .leaf("Icons", gb: 0.24),
                        .leaf("Downloads", gb: 0.22),
                        .leaf("Metadata", gb: 0.15),
                        .leaf("Other", gb: 0.29, kind: .aggregate)
                    ]),
                    .branch("Containers", gb: 0.8, children: [
                        .leaf("Group Containers", gb: 0.35),
                        .leaf("Data", gb: 0.24),
                        .leaf("Shared", gb: 0.09),
                        .leaf("Other", gb: 0.12, kind: .aggregate)
                    ])
                ]),
                .branch("Caches", gb: 3.6, children: [
                    .branch("com.apple.Safari", gb: 1.2, children: [
                        .leaf("WebKit", gb: 0.42),
                        .leaf("NetworkCache", gb: 0.31),
                        .leaf("Previews", gb: 0.14),
                        .leaf("Other", gb: 0.33, kind: .aggregate)
                    ]),
                    .branch("com.apple.dt.Xcode", gb: 1.1, children: [
                        .leaf("Previews", gb: 0.34),
                        .leaf("BuildSystem", gb: 0.26),
                        .leaf("Documentation", gb: 0.15),
                        .leaf("Other", gb: 0.35, kind: .aggregate)
                    ]),
                    .branch("Metadata", gb: 0.7, children: [
                        .leaf("Spotlight", gb: 0.31),
                        .leaf("QuickLook", gb: 0.16),
                        .leaf("Other", gb: 0.23, kind: .aggregate)
                    ]),
                    .leaf("smaller objects...", gb: 0.6, kind: .aggregate)
                ]),
                .branch("Frameworks", gb: 2.4, children: [
                    .leaf("SwiftUI.framework", gb: 0.6),
                    .leaf("AppKit.framework", gb: 0.5),
                    .leaf("Metal.framework", gb: 0.4),
                    .leaf("Other", gb: 0.9, kind: .aggregate)
                ]),
                .branch("Preferences", gb: 0.8, children: [
                    .leaf("com.apple.finder.plist", gb: 0.1),
                    .leaf("ByHost", gb: 0.2),
                    .leaf("Other", gb: 0.5, kind: .aggregate)
                ])
            ]
        )

        let volumes = DiskItem.branch(
            "Volumes",
            gb: 5.3,
            children: [
                .branch("Preboot", gb: 1.8, children: [
                    .leaf("Cryptexes", gb: 0.8),
                    .leaf("boot", gb: 0.5),
                    .leaf("Other", gb: 0.5, kind: .aggregate)
                ]),
                .branch("VM", gb: 1.6, children: [
                    .leaf("swapfile0", gb: 0.6),
                    .leaf("sleepimage", gb: 0.7),
                    .leaf("swapfile1", gb: 0.3)
                ]),
                .branch("Recovery", gb: 1.1, children: [
                    .leaf("BaseSystem", gb: 0.7),
                    .leaf("Diagnostics", gb: 0.4)
                ]),
                .leaf("Update", gb: 0.8)
            ]
        )

        let system = DiskItem.branch(
            "System",
            gb: 25.9,
            children: [
                library,
                volumes,
                .branch("Applications", gb: 0.7428, children: [
                    .leaf("Utilities", gb: 0.29),
                    .leaf("System Settings.app", gb: 0.17),
                    .leaf("Finder.app", gb: 0.09),
                    .leaf("Other", gb: 0.19, kind: .aggregate)
                ]),
                .branch("iOSSupport", gb: 0.222, children: [
                    .leaf("Symbols", gb: 0.11),
                    .leaf("DeviceSupport", gb: 0.08),
                    .leaf("Other", gb: 0.032, kind: .aggregate)
                ]),
                .leaf("smaller objects...", gb: 0.007, kind: .aggregate)
            ]
        )

        let root = DiskItem.branch(
            "Disks and Folders",
            gb: 25.9,
            children: [
                .branch("Macintosh HD", gb: 25.9, children: [system])
            ]
        )

        return root
    }
}

public extension DiskItem {
    static func leaf(_ name: String, gb: Double, kind: ItemKind = .file) -> DiskItem {
        DiskItem(name: name, byteCount: Int64(gb * 1_000_000_000), kind: kind)
    }

    static func branch(_ name: String, gb: Double, children: [DiskItem]) -> DiskItem {
        DiskItem(name: name, byteCount: Int64(gb * 1_000_000_000), kind: .folder, children: children)
    }
}

public extension [DiskItem] {
    func sortedBySizeDescending() -> [DiskItem] {
        sorted { lhs, rhs in
            if lhs.byteCount == rhs.byteCount {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }

            return lhs.byteCount > rhs.byteCount
        }
    }
}
