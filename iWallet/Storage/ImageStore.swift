import Foundation

enum ImageStore {
    static func load(_ fileName: String?) -> Data? {
        guard let fileName, let url = try? url(for: fileName) else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    static func save(_ data: Data?) throws -> String? {
        guard let data else { return nil }
        let fileName = UUID().uuidString + ".image"
        try write(data, to: url(for: fileName))
        return fileName
    }

    static func restore(_ data: Data, named fileName: String) throws -> Bool {
        let fileURL = try url(for: fileName)
        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return false }
        try write(data, to: fileURL)
        return true
    }

    private static func write(_ data: Data, to url: URL) throws {
        var fileURL = url
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try fileURL.setResourceValues(values)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    static func remove(_ fileName: String?) {
        guard let fileName, let fileURL = try? url(for: fileName) else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static func url(for fileName: String) throws -> URL {
        guard fileName.hasSuffix(".image"), UUID(uuidString: String(fileName.dropLast(6))) != nil else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("CardImages", isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }
}
