import Foundation
import CanDiskCore
import ServiceManagement

final class AdminDiskScanner: @unchecked Sendable {
    private let service: SMAppService
    private let requestID: String
    private let lock = NSLock()
    private var activeConnection: NSXPCConnection?

    init(
        service: SMAppService = .daemon(plistName: PrivilegedScannerConstants.daemonPlistName),
        requestID: String = UUID().uuidString
    ) {
        self.service = service
        self.requestID = requestID
    }

    var status: SMAppService.Status {
        service.status
    }

    func scanLocalDisk(onProgress: (@Sendable (DiskScanner.Progress) -> Void)? = nil) async throws -> DiskScanner.Result {
        try await scan(url: URL(fileURLWithPath: "/"), label: "Macintosh HD", onProgress: onProgress)
    }

    func scan(
        url: URL,
        label: String? = nil,
        onProgress: (@Sendable (DiskScanner.Progress) -> Void)? = nil
    ) async throws -> DiskScanner.Result {
        try requestAuthorization()
        return try await scanAuthorized(url: url, label: label, onProgress: onProgress)
    }

    func requestAuthorization() throws {
        try validateBundleLayout()

        switch service.status {
        case .enabled:
            return
        case .notFound:
            if isLegacyDevelopmentHelperInstalled {
                return
            }

            throw helperNotFoundError()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
            throw PrivilegedScannerError.helperRequiresApproval
        case .notRegistered:
            do {
                try service.register()
            } catch {
                switch service.status {
                case .enabled:
                    return
                case .requiresApproval:
                    SMAppService.openSystemSettingsLoginItems()
                    throw PrivilegedScannerError.helperRequiresApproval
                case .notFound:
                    if isLegacyDevelopmentHelperInstalled {
                        return
                    }

                    throw helperNotFoundError()
                case .notRegistered:
                    throw error
                @unknown default:
                    throw error
                }
            }

            if service.status == .enabled {
                return
            }

            SMAppService.openSystemSettingsLoginItems()
            throw PrivilegedScannerError.helperRequiresApproval
        @unknown default:
            throw PrivilegedScannerError.remoteFailure("Unknown privileged helper status.")
        }
    }

    private var isLegacyDevelopmentHelperInstalled: Bool {
        let fileManager = FileManager.default
        return fileManager.isExecutableFile(atPath: legacyHelperPath)
            && fileManager.fileExists(atPath: legacyLaunchDaemonPlistPath)
    }

    private func validateBundleLayout() throws {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        let executablePath = Bundle.main.executableURL?.standardizedFileURL.path ?? "unknown executable"

        guard bundleURL.pathExtension == "app" else {
            throw PrivilegedScannerError.helperBundleInvalid(
                """
                CanDisk is running outside an app bundle: \(executablePath). Privileged helper registration only works from CanDisk.app. Run scripts/build-app.sh, then open /Users/dillon/Documents/Codex/2026-07-01/can/.build/debug/CanDisk.app.
                """
            )
        }

        let paths = helperBundlePaths(bundleURL: bundleURL)
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: paths.plist.path) else {
            throw PrivilegedScannerError.helperBundleInvalid(
                "Missing privileged helper launch daemon plist at \(paths.plist.path). Rebuild with scripts/build-app.sh."
            )
        }

        guard fileManager.isExecutableFile(atPath: paths.helper.path) else {
            throw PrivilegedScannerError.helperBundleInvalid(
                "Missing executable privileged helper at \(paths.helper.path). Rebuild with scripts/build-app.sh."
            )
        }
    }

    private func helperNotFoundError() -> PrivilegedScannerError {
        return .helperBundleInvalid(
            """
            This debug build is ad-hoc signed, so macOS will not register its bundled LaunchDaemon with SMAppService. Use a Developer ID signed and notarized app, or install the local development helper.
            """
        )
    }

    private func helperBundlePaths(bundleURL: URL) -> (plist: URL, helper: URL) {
        (
            plist: bundleURL.appending(path: "Contents/Library/LaunchDaemons/\(PrivilegedScannerConstants.daemonPlistName)"),
            helper: bundleURL.appending(path: "Contents/Resources/CanDiskPrivilegedHelper")
        )
    }

    private var legacyHelperPath: String {
        "/Library/PrivilegedHelperTools/\(PrivilegedScannerConstants.machServiceName)"
    }

    private var legacyLaunchDaemonPlistPath: String {
        "/Library/LaunchDaemons/\(PrivilegedScannerConstants.daemonPlistName)"
    }

    func scanAuthorized(
        url: URL,
        label: String? = nil,
        onProgress: (@Sendable (DiskScanner.Progress) -> Void)? = nil
    ) async throws -> DiskScanner.Result {
        let request = PrivilegedScanRequest(
            id: requestID,
            path: url.standardizedFileURL.path,
            displayName: label ?? url.lastPathComponent.nilIfEmpty
        )
        let requestData = try PrivilegedScannerCodec.encode(request)
        let receiver = AdminScanProgressReceiver(requestID: requestID, onProgress: onProgress)
        let connection = makeConnection(progressReceiver: receiver)
        let continuationBox = ScanContinuationBox()

        setActiveConnection(connection)
        connection.resume()
        defer {
            connection.invalidate()
            clearActiveConnection(connection)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                continuationBox.set(continuation)
                let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                    continuationBox.resume(throwing: error)
                } as? PrivilegedDiskScannerXPCProtocol

                guard let proxy else {
                    continuationBox.resume(throwing: PrivilegedScannerError.remoteFailure("Unable to create privileged helper proxy."))
                    return
                }

                proxy.scan(requestData) { responseData, error in
                    if let error {
                        continuationBox.resume(throwing: error)
                        return
                    }

                    guard let responseData else {
                        continuationBox.resume(throwing: PrivilegedScannerError.emptyResponse)
                        return
                    }

                    do {
                        let payload = try PrivilegedScannerCodec.decode(PrivilegedScanResultPayload.self, from: responseData)
                        continuationBox.resume(returning: payload.result)
                    } catch {
                        continuationBox.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancelCurrentScan()
            continuationBox.resume(throwing: CancellationError())
        }
    }

    private func makeConnection(progressReceiver: AdminScanProgressReceiver) -> NSXPCConnection {
        let connection = NSXPCConnection(
            machServiceName: PrivilegedScannerConstants.machServiceName,
            options: .privileged
        )
        connection.remoteObjectInterface = NSXPCInterface(with: PrivilegedDiskScannerXPCProtocol.self)
        connection.exportedInterface = NSXPCInterface(with: PrivilegedDiskScannerProgressXPCProtocol.self)
        connection.exportedObject = progressReceiver
        connection.invalidationHandler = { [weak self, weak connection] in
            guard let connection else {
                return
            }

            self?.clearActiveConnection(connection)
        }
        connection.interruptionHandler = { [weak self, weak connection] in
            guard let connection else {
                return
            }

            self?.clearActiveConnection(connection)
        }
        return connection
    }

    private func setActiveConnection(_ connection: NSXPCConnection) {
        lock.lock()
        activeConnection = connection
        lock.unlock()
    }

    private func clearActiveConnection(_ connection: NSXPCConnection) {
        lock.lock()
        if activeConnection === connection {
            activeConnection = nil
        }
        lock.unlock()
    }

    private func cancelCurrentScan() {
        lock.lock()
        let connection = activeConnection
        activeConnection = nil
        lock.unlock()

        guard let connection else {
            return
        }

        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in } as? PrivilegedDiskScannerXPCProtocol
        proxy?.cancelScan(identifier: requestID) { _ in }
        connection.invalidate()
    }
}

private final class AdminScanProgressReceiver: NSObject, PrivilegedDiskScannerProgressXPCProtocol {
    private let requestID: String
    private let onProgress: (@Sendable (DiskScanner.Progress) -> Void)?

    init(requestID: String, onProgress: (@Sendable (DiskScanner.Progress) -> Void)?) {
        self.requestID = requestID
        self.onProgress = onProgress
    }

    func scannerDidUpdateProgress(_ progressData: NSData) {
        guard let payload = try? PrivilegedScannerCodec.decode(PrivilegedScanProgressPayload.self, from: progressData),
              payload.requestID == requestID else {
            return
        }

        onProgress?(payload.progress)
    }
}

private final class ScanContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<DiskScanner.Result, any Error>?

    func set(_ continuation: CheckedContinuation<DiskScanner.Result, any Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func resume(returning result: DiskScanner.Result) {
        let continuation = takeContinuation()
        continuation?.resume(returning: result)
    }

    func resume(throwing error: any Error) {
        let continuation = takeContinuation()
        continuation?.resume(throwing: error)
    }

    private func takeContinuation() -> CheckedContinuation<DiskScanner.Result, any Error>? {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        return continuation
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
