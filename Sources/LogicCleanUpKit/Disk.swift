import Foundation
import AppKit

public struct DiskStats: Equatable {
    public var bytes: Int64 = 0
    public var files: Int = 0
    public init(bytes: Int64 = 0, files: Int = 0) {
        self.bytes = bytes
        self.files = files
    }
}

public enum Disk {

    /// Размер на диске (allocated) и число файлов внутри каталога/пакета.
    public static func stats(_ url: URL) -> DiskStats {
        var result = DiskStats()
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileAllocatedSizeKey,
                                      .totalFileAllocatedSizeKey, .fileSizeKey]
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url,
                                             includingPropertiesForKeys: keys,
                                             options: [],
                                             errorHandler: { _, _ in true }) else { return result }
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            result.files += 1
            let allocated = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
            result.bytes += Int64(max(allocated, 0))
        }
        return result
    }

    public static var trashURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
    }

    public static func trashStats() -> DiskStats {
        stats(trashURL)
    }

    public static func folderSize(_ url: URL) -> Int64 {
        stats(url).bytes
    }
}
