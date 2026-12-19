import Foundation

public enum LocalFile {
    /// False for a file that iCloud keeps only in the cloud. Such a file can be moved and
    /// sorted by its name, but reading what is inside would download it, so nothing does.
    public static func isOnDisk(_ path: String) -> Bool {
        #if canImport(Darwin)
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus == .notDownloaded {
            return false
        }
        #endif
        return true
    }
}
