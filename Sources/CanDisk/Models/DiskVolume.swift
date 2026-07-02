import Foundation

struct DiskVolume: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var mountURL: URL
    var bsdName: String?
    var fileSystemName: String?
    var deviceName: String?
    var protocolName: String?
    var totalCapacity: Int64?
    var availableCapacity: Int64?
    var importantAvailableCapacity: Int64?
    var mediaSize: Int64?
    var isInternal: Bool
    var isRemovable: Bool
    var isEjectable: Bool
    var isReadOnly: Bool
    var isEncrypted: Bool?
    var supportsFileCloning: Bool?

    init(
        name: String,
        mountURL: URL,
        bsdName: String? = nil,
        fileSystemName: String? = nil,
        deviceName: String? = nil,
        protocolName: String? = nil,
        totalCapacity: Int64? = nil,
        availableCapacity: Int64? = nil,
        importantAvailableCapacity: Int64? = nil,
        mediaSize: Int64? = nil,
        isInternal: Bool = false,
        isRemovable: Bool = false,
        isEjectable: Bool = false,
        isReadOnly: Bool = false,
        isEncrypted: Bool? = nil,
        supportsFileCloning: Bool? = nil
    ) {
        self.id = mountURL.standardizedFileURL.path
        self.name = name
        self.mountURL = mountURL
        self.bsdName = bsdName
        self.fileSystemName = fileSystemName
        self.deviceName = deviceName
        self.protocolName = protocolName
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
        self.importantAvailableCapacity = importantAvailableCapacity
        self.mediaSize = mediaSize
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isReadOnly = isReadOnly
        self.isEncrypted = isEncrypted
        self.supportsFileCloning = supportsFileCloning
    }

    var availableCapacityForDisplay: Int64? {
        importantAvailableCapacity ?? availableCapacity
    }

    var usedCapacity: Int64? {
        guard let totalCapacity, let availableCapacity = availableCapacityForDisplay else {
            return nil
        }

        return max(totalCapacity - availableCapacity, 0)
    }

    var usedFraction: Double {
        guard let totalCapacity, totalCapacity > 0, let usedCapacity else {
            return 0
        }

        return min(max(Double(usedCapacity) / Double(totalCapacity), 0), 1)
    }

    var displayCapacity: String {
        guard let totalCapacity else {
            return "Unknown size"
        }

        return ByteCountFormatter.string(fromByteCount: totalCapacity, countStyle: .file)
    }

    var displayAvailableCapacity: String {
        guard let availableCapacity = availableCapacityForDisplay else {
            return "Unknown free"
        }

        return "\(ByteCountFormatter.string(fromByteCount: availableCapacity, countStyle: .file)) free"
    }

    var detailText: String {
        [
            fileSystemName,
            isInternal ? "Internal" : nil,
            isRemovable ? "Removable" : nil,
            isEncrypted == true ? "Encrypted" : nil,
            supportsFileCloning == true ? "APFS cloning" : nil
        ]
        .compactMap { $0 }
        .joined(separator: " • ")
        .nilIfEmpty ?? mountURL.path
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
