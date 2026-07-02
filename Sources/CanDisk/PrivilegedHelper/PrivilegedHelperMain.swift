import CanDiskCore
import Foundation

@main
struct CanDiskPrivilegedHelperMain {
    static func main() {
        let delegate = PrivilegedScannerListenerDelegate()
        let listener = NSXPCListener(machServiceName: PrivilegedScannerConstants.machServiceName)
        listener.delegate = delegate
        listener.resume()

        withExtendedLifetime(delegate) {
            RunLoop.current.run()
        }
    }
}

private final class PrivilegedScannerListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let scannerService = PrivilegedScannerService()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: PrivilegedDiskScannerXPCProtocol.self)
        newConnection.exportedObject = scannerService
        newConnection.remoteObjectInterface = NSXPCInterface(with: PrivilegedDiskScannerProgressXPCProtocol.self)
        newConnection.resume()
        return true
    }
}

private final class PrivilegedScannerService: NSObject, PrivilegedDiskScannerXPCProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var scans: [String: Task<DiskScanner.Result, any Error>] = [:]

    func scan(_ requestData: NSData, withReply reply: @escaping (NSData?, NSError?) -> Void) {
        let request: PrivilegedScanRequest
        do {
            request = try PrivilegedScannerCodec.decode(PrivilegedScanRequest.self, from: requestData)
        } catch {
            reply(nil, error as NSError)
            return
        }

        let replyBox = HelperReplyBox(reply: reply)
        let progressReporter = HelperProgressReporter(
            requestID: request.id,
            proxy: NSXPCConnection.current()?.remoteObjectProxyWithErrorHandler { _ in }
                as? PrivilegedDiskScannerProgressXPCProtocol
        )

        let task = Task.detached(priority: .userInitiated) {
            let scanner = DiskScanner()
            let result = try await scanner.scan(url: URL(fileURLWithPath: request.path)) { progress in
                progressReporter.report(progress)
            }

            if let displayName = request.displayName?.nilIfEmpty {
                return DiskScanner.Result(
                    root: result.root.renamed(displayName),
                    skippedItems: result.skippedItems
                )
            }

            return result
        }

        set(task, for: request.id)

        Task {
            defer {
                removeScan(identifier: request.id)
            }

            do {
                let result = try await task.value
                let payload = PrivilegedScanResultPayload(requestID: request.id, result: result)
                let responseData = try PrivilegedScannerCodec.encode(payload)
                replyBox.succeed(responseData)
            } catch is CancellationError {
                replyBox.fail(CancellationError() as NSError)
            } catch {
                replyBox.fail(error as NSError)
            }
        }
    }

    func cancelScan(identifier: String, withReply reply: @escaping (Bool) -> Void) {
        let task = removeScan(identifier: identifier)
        task?.cancel()
        reply(task != nil)
    }

    private func set(_ task: Task<DiskScanner.Result, any Error>, for identifier: String) {
        lock.lock()
        scans[identifier]?.cancel()
        scans[identifier] = task
        lock.unlock()
    }

    @discardableResult
    private func removeScan(identifier: String) -> Task<DiskScanner.Result, any Error>? {
        lock.lock()
        let task = scans.removeValue(forKey: identifier)
        lock.unlock()
        return task
    }
}

private final class HelperProgressReporter: @unchecked Sendable {
    private let requestID: String
    private let proxy: PrivilegedDiskScannerProgressXPCProtocol?

    init(requestID: String, proxy: PrivilegedDiskScannerProgressXPCProtocol?) {
        self.requestID = requestID
        self.proxy = proxy
    }

    func report(_ progress: DiskScanner.Progress) {
        guard let proxy,
              let data = try? PrivilegedScannerCodec.encode(
                PrivilegedScanProgressPayload(requestID: requestID, progress: progress)
              ) else {
            return
        }

        proxy.scannerDidUpdateProgress(data)
    }
}

private final class HelperReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var reply: ((NSData?, NSError?) -> Void)?

    init(reply: @escaping (NSData?, NSError?) -> Void) {
        self.reply = reply
    }

    func succeed(_ data: NSData) {
        let reply = takeReply()
        reply?(data, nil)
    }

    func fail(_ error: NSError) {
        let reply = takeReply()
        reply?(nil, error)
    }

    private func takeReply() -> ((NSData?, NSError?) -> Void)? {
        lock.lock()
        let reply = reply
        self.reply = nil
        lock.unlock()
        return reply
    }
}

private extension DiskItem {
    func renamed(_ name: String) -> DiskItem {
        DiskItem(
            id: id,
            name: name,
            url: url,
            byteCount: byteCount,
            kind: kind,
            children: children,
            isScanBoundary: isScanBoundary
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
