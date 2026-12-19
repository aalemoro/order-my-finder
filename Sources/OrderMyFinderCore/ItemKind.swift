import Foundation

/// Kinds of item that are recognised by what they are, not by what they are about.
/// Where these go is a habit of the person, so the model does not guess.
public enum ItemKind: String, Codable, CaseIterable {
    case regular
    case screenshot
    case screenRecording
    case installer
    /// Left behind by a program that did not close cleanly (`~$report.docx`).
    case temporary
    /// A download that has not finished. Never touched.
    case partialDownload
    /// Written by a program next to the project it was working on (`.RData`, `.Rhistory`).
    case service

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf"]
    static let screenshotPrefixes = [
        "screenshot", "screen shot", "schermata", "istantanea", "captura de pantalla",
        "bildschirmfoto", "capture d", "cleanshot",
    ]
    static let recordingPrefixes = ["screen recording", "registrazione schermo"]
    static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "msi", "exe"]
    static let partialExtensions: Set<String> = ["crdownload", "download", "part", "partial"]
    static let archiveExtensions: Set<String> = ["zip", "tar", "gz", "tgz", "rar", "7z", "bz2", "xz"]
    public static let serviceNames: Set<String> = [".rdata", ".rhistory", ".rapp.history"]

    public static func detect(name: String, isDirectory: Bool) -> ItemKind {
        let lower = name.lowercased()
        let ext = Tokenizer.split(name: name).ext
        if partialExtensions.contains(ext) { return .partialDownload }
        if isDirectory { return .regular }
        if lower.hasPrefix("~$") || lower.hasPrefix(".~lock.") || ext == "tmp" { return .temporary }
        if serviceNames.contains(lower) { return .service }
        if imageExtensions.contains(ext), screenshotPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return .screenshot
        }
        if ["mov", "mp4"].contains(ext), recordingPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return .screenRecording
        }
        if installerExtensions.contains(ext) { return .installer }
        return .regular
    }

    static func isArchive(name: String) -> Bool {
        archiveExtensions.contains(Tokenizer.split(name: name).ext)
    }
}
