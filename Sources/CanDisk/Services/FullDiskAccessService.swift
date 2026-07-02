import Foundation

enum FullDiskAccessStatus: Equatable, Sendable {
    case granted
    case denied(String)
    case unavailable

    var isGranted: Bool {
        if case .granted = self {
            return true
        }

        return false
    }
}

struct FullDiskAccessService: Sendable {
    func status() -> FullDiskAccessStatus {
        for url in protectedProbeURLs() {
            guard FileManager.default.fileExists(atPath: url.path) else {
                continue
            }

            do {
                let values = try url.resourceValues(forKeys: [.isDirectoryKey])
                if values.isDirectory == true {
                    _ = try FileManager.default.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: [.nameKey],
                        options: [.skipsHiddenFiles]
                    )
                } else {
                    let handle = try FileHandle(forReadingFrom: url)
                    try? handle.close()
                }

                return .granted
            } catch {
                return .denied(url.path)
            }
        }

        return .unavailable
    }

    func accessTargetDescription() -> String {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            return bundleURL.lastPathComponent
        }

        let executablePath = Bundle.main.executableURL?.path
            ?? ProcessInfo.processInfo.arguments.first
            ?? "CanDisk"
        return URL(fileURLWithPath: executablePath).lastPathComponent
    }

    private func protectedProbeURLs() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appending(path: "Library/Mail"),
            home.appending(path: "Library/Messages"),
            home.appending(path: "Library/Safari"),
            home.appending(path: "Library/Application Support/com.apple.TCC")
        ]
    }
}
