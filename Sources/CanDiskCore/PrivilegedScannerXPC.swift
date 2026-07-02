import Foundation

public enum PrivilegedScannerConstants {
    public static let machServiceName = "network.dillon.candisk.privileged-helper"
    public static let daemonPlistName = "network.dillon.candisk.privileged-helper.plist"
}

public struct PrivilegedScanRequest: Codable, Sendable {
    public var id: String
    public var path: String
    public var displayName: String?

    public init(id: String, path: String, displayName: String?) {
        self.id = id
        self.path = path
        self.displayName = displayName
    }
}

public struct PrivilegedScanProgressPayload: Codable, Sendable {
    public var requestID: String
    public var progress: DiskScanner.Progress

    public init(requestID: String, progress: DiskScanner.Progress) {
        self.requestID = requestID
        self.progress = progress
    }
}

public struct PrivilegedScanResultPayload: Codable, Sendable {
    public var requestID: String
    public var result: DiskScanner.Result

    public init(requestID: String, result: DiskScanner.Result) {
        self.requestID = requestID
        self.result = result
    }
}

public enum PrivilegedScannerCodec {
    public static func encode<T: Encodable>(_ value: T) throws -> NSData {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(value) as NSData
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: NSData) throws -> T {
        try PropertyListDecoder().decode(type, from: data as Data)
    }
}

@objc public protocol PrivilegedDiskScannerXPCProtocol {
    func scan(_ requestData: NSData, withReply reply: @escaping (NSData?, NSError?) -> Void)
    func cancelScan(identifier: String, withReply reply: @escaping (Bool) -> Void)
}

@objc public protocol PrivilegedDiskScannerProgressXPCProtocol {
    func scannerDidUpdateProgress(_ progressData: NSData)
}

public enum PrivilegedScannerError: LocalizedError {
    case helperNotRegistered
    case helperRequiresApproval
    case helperNotFound
    case helperBundleInvalid(String)
    case emptyResponse
    case remoteFailure(String)

    public var errorDescription: String? {
        switch self {
        case .helperNotRegistered:
            return "The privileged helper is not registered."
        case .helperRequiresApproval:
            return "Approve CanDisk in System Settings > General > Login Items & Extensions, then run the administrator scan again."
        case .helperNotFound:
            return "The privileged helper was not found in the CanDisk app bundle."
        case .helperBundleInvalid(let message):
            return message
        case .emptyResponse:
            return "The privileged helper returned no scan data."
        case .remoteFailure(let message):
            return message
        }
    }

    public var nsError: NSError {
        NSError(
            domain: "CanDisk.PrivilegedScanner",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: errorDescription ?? "Privileged scanner failed."]
        )
    }
}
