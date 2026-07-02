import DiskArbitration
import Foundation
import IOKit

struct DiskVolumeService: Sendable {
    func mountedVolumes() -> [DiskVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeLocalizedNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsReadOnlyKey,
            .volumeSupportsFileCloningKey
        ]

        var urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        if !urls.contains(where: { $0.standardizedFileURL.path == "/" }) {
            urls.insert(URL(fileURLWithPath: "/"), at: 0)
        }

        let session = DASessionCreate(kCFAllocatorDefault)
        return urls
            .map { volume(for: $0, keys: keys, session: session) }
            .sorted(by: sortVolumes)
    }

    private func volume(for url: URL, keys: [URLResourceKey], session: DASession?) -> DiskVolume {
        let values = try? url.resourceValues(forKeys: Set(keys))
        let diskInfo = diskArbitrationInfo(for: url, session: session)
        let displayName = values?.volumeLocalizedName
            ?? values?.volumeName
            ?? diskInfo.volumeName
            ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)

        return DiskVolume(
            name: displayName.nilIfEmpty ?? url.path,
            mountURL: url,
            bsdName: diskInfo.bsdName,
            fileSystemName: diskInfo.fileSystemName,
            deviceName: diskInfo.deviceName,
            protocolName: diskInfo.protocolName,
            totalCapacity: int64(values?.volumeTotalCapacity) ?? diskInfo.mediaSize,
            availableCapacity: int64(values?.volumeAvailableCapacity),
            importantAvailableCapacity: values?.volumeAvailableCapacityForImportantUsage,
            mediaSize: diskInfo.mediaSize,
            isInternal: values?.volumeIsInternal ?? diskInfo.isInternal ?? false,
            isRemovable: values?.volumeIsRemovable ?? diskInfo.isRemovable ?? false,
            isEjectable: values?.volumeIsEjectable ?? diskInfo.isEjectable ?? false,
            isReadOnly: values?.volumeIsReadOnly ?? diskInfo.isReadOnly ?? false,
            isEncrypted: diskInfo.isEncrypted,
            supportsFileCloning: values?.volumeSupportsFileCloning
        )
    }

    private func diskArbitrationInfo(for url: URL, session: DASession?) -> DiskArbitrationInfo {
        guard
            let session,
            let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL)
        else {
            return DiskArbitrationInfo()
        }

        let description = DADiskCopyDescription(disk) as NSDictionary?
        let media = DADiskCopyIOMedia(disk)
        let ioMediaSize = ioRegistryInt64(media, key: "Size")
        if media != IO_OBJECT_NULL {
            IOObjectRelease(media)
        }

        return DiskArbitrationInfo(
            bsdName: string(description, key: kDADiskDescriptionMediaBSDNameKey),
            volumeName: string(description, key: kDADiskDescriptionVolumeNameKey),
            fileSystemName: string(description, key: kDADiskDescriptionVolumeKindKey)
                ?? string(description, key: kDADiskDescriptionVolumeTypeKey),
            deviceName: [
                string(description, key: kDADiskDescriptionDeviceVendorKey),
                string(description, key: kDADiskDescriptionDeviceModelKey)
            ]
            .compactMap { $0?.nilIfEmpty }
            .joined(separator: " ")
            .nilIfEmpty,
            protocolName: string(description, key: kDADiskDescriptionDeviceProtocolKey),
            mediaSize: int64(number(description, key: kDADiskDescriptionMediaSizeKey)) ?? ioMediaSize,
            isInternal: bool(description, key: kDADiskDescriptionDeviceInternalKey),
            isRemovable: bool(description, key: kDADiskDescriptionMediaRemovableKey),
            isEjectable: bool(description, key: kDADiskDescriptionMediaEjectableKey),
            isReadOnly: bool(description, key: kDADiskDescriptionMediaWritableKey).map { !$0 },
            isEncrypted: bool(description, key: kDADiskDescriptionMediaEncryptedKey)
        )
    }

    private func sortVolumes(_ lhs: DiskVolume, _ rhs: DiskVolume) -> Bool {
        if lhs.mountURL.path == "/" {
            return true
        }

        if rhs.mountURL.path == "/" {
            return false
        }

        if lhs.isInternal != rhs.isInternal {
            return lhs.isInternal
        }

        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    private func string(_ dictionary: NSDictionary?, key: CFString) -> String? {
        dictionary?[key] as? String
    }

    private func number(_ dictionary: NSDictionary?, key: CFString) -> NSNumber? {
        dictionary?[key] as? NSNumber
    }

    private func bool(_ dictionary: NSDictionary?, key: CFString) -> Bool? {
        dictionary?[key] as? Bool
    }

    private func int64(_ value: Int?) -> Int64? {
        value.map(Int64.init)
    }

    private func int64(_ value: NSNumber?) -> Int64? {
        value?.int64Value
    }

    private func ioRegistryInt64(_ service: io_service_t, key: String) -> Int64? {
        guard service != IO_OBJECT_NULL else {
            return nil
        }

        let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? NSNumber)?.int64Value
    }
}

private struct DiskArbitrationInfo {
    var bsdName: String?
    var volumeName: String?
    var fileSystemName: String?
    var deviceName: String?
    var protocolName: String?
    var mediaSize: Int64?
    var isInternal: Bool?
    var isRemovable: Bool?
    var isEjectable: Bool?
    var isReadOnly: Bool?
    var isEncrypted: Bool?
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
