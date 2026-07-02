import Foundation

struct CollectedItem: Identifiable, Hashable, Sendable {
    let id: URL
    var url: URL
    var byteCount: Int64?

    init(url: URL, byteCount: Int64?) {
        let standardizedURL = url.standardizedFileURL
        self.id = standardizedURL
        self.url = standardizedURL
        self.byteCount = byteCount
    }

    var name: String {
        url.lastPathComponent.nilIfEmpty ?? url.path
    }

    var displaySize: String {
        guard let byteCount else {
            return "Unknown size"
        }

        return ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
