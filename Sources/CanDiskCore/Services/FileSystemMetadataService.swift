import Darwin
import Foundation

public struct ScanOptions: Sendable {
    public var maximumDisplayDepth: Int
    public var maximumChildrenPerFolder: Int
    public var minimumVisibleBytes: Int64
    public var staysOnInitialFileSystem: Bool
    public var treatsPackagesAsSingleItems: Bool
    public var measuresDepthLimitedDirectories: Bool

    public init(
        maximumDisplayDepth: Int = 16,
        maximumChildrenPerFolder: Int = 96,
        minimumVisibleBytes: Int64 = 1_000_000,
        staysOnInitialFileSystem: Bool = true,
        treatsPackagesAsSingleItems: Bool = true,
        measuresDepthLimitedDirectories: Bool = true
    ) {
        self.maximumDisplayDepth = maximumDisplayDepth
        self.maximumChildrenPerFolder = maximumChildrenPerFolder
        self.minimumVisibleBytes = minimumVisibleBytes
        self.staysOnInitialFileSystem = staysOnInitialFileSystem
        self.treatsPackagesAsSingleItems = treatsPackagesAsSingleItems
        self.measuresDepthLimitedDirectories = measuresDepthLimitedDirectories
    }
}

struct FileSystemIdentity: Hashable, Sendable {
    var device: Int32
    var inode: UInt64
}

struct FileSystemMetadata: Sendable {
    var name: String?
    var isDirectory: Bool
    var isSymbolicLink: Bool
    var isPackage: Bool
    var allocatedByteCount: Int64
    var identity: FileSystemIdentity?
    var linkCount: UInt16
}

struct FileSystemMetadataService: Sendable {
    private let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isRegularFileKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .fileAllocatedSizeKey,
        .totalFileAllocatedSizeKey,
        .fileSizeKey,
        .nameKey,
        .mayShareFileContentKey
    ]

    var prefetchedResourceKeys: [URLResourceKey] {
        Array(resourceKeys)
    }

    func metadata(for url: URL) throws -> FileSystemMetadata {
        let resourceValues = try url.resourceValues(forKeys: resourceKeys)
        let stat = posixStat(for: url)
        let resourceBytes = Int64(
            resourceValues.totalFileAllocatedSize
                ?? resourceValues.fileAllocatedSize
                ?? resourceValues.fileSize
                ?? 0
        )

        return FileSystemMetadata(
            name: resourceValues.name,
            isDirectory: resourceValues.isDirectory == true && resourceValues.isSymbolicLink != true,
            isSymbolicLink: resourceValues.isSymbolicLink == true,
            isPackage: resourceValues.isPackage == true,
            allocatedByteCount: max(resourceBytes, stat?.allocatedByteCount ?? 0),
            identity: stat?.identity,
            linkCount: stat?.linkCount ?? 1
        )
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: prefetchedResourceKeys,
            options: []
        )
    }

    private func posixStat(for url: URL) -> FileSystemStat? {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in
            guard let path else {
                return Int32(-1)
            }

            return lstat(path, &info)
        }

        guard status == 0 else {
            return nil
        }

        return FileSystemStat(
            identity: FileSystemIdentity(device: info.st_dev, inode: info.st_ino),
            linkCount: info.st_nlink,
            allocatedByteCount: max(info.st_blocks * 512, 0)
        )
    }
}

private struct FileSystemStat: Sendable {
    var identity: FileSystemIdentity
    var linkCount: UInt16
    var allocatedByteCount: Int64
}
