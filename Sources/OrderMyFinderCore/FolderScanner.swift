import Foundation

/// Reads the text inside a file, for the formats it knows. The app adds PDFs and
/// documents on top of the plain-text reader below.
public protocol TextExtractor {
    func text(atPath path: String, ext: String, size: Int64) -> String?
}

public struct PlainTextExtractor: TextExtractor {
    public static let extensions: Set<String> = [
        "txt", "md", "r", "rmd", "rhistory", "py", "csv", "tsv", "tex", "do", "swift",
        "c", "h", "cpp", "js", "ts", "sql", "log",
    ]

    public init() {}

    public func text(atPath path: String, ext: String, size: Int64) -> String? {
        guard PlainTextExtractor.extensions.contains(ext), size <= 2_000_000, LocalFile.isOnDisk(path),
              let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 20_000), !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Walks the inboxes and the main folders and returns a snapshot of them.
public struct FolderScanner {
    /// Files the system or Finder keeps for itself. Never listed, never moved.
    public static let ignoredNames: Set<String> = [
        ".DS_Store", ".localized", "Icon\r", ".Trash", ".TemporaryItems", ".Spotlight-V100",
        ".fseventsd", ".DocumentRevisions-V100", "desktop.ini", "Thumbs.db", "$RECYCLE.BIN",
    ]

    static let atomicMarkers: Set<String> = [
        ".git", ".hg", ".svn", "Package.swift", "package.json", "node_modules", "pyproject.toml",
        "Cargo.toml", "go.mod", "pom.xml", "build.gradle", "CMakeLists.txt", "Makefile",
    ]
    static let atomicChildExtensions: Set<String> = ["xcodeproj", "xcworkspace", "rproj", "sln"]
    static let packageExtensions: Set<String> = [
        "app", "xcodeproj", "xcworkspace", "photoslibrary", "rtfd", "key", "pages", "numbers",
        "bundle", "framework", "playground", "logicx", "band", "fcpbundle", "imovielibrary",
        "musiclibrary", "sparsebundle", "download",
    ]

    public var extractor: TextExtractor
    public var maxDepth: Int
    public var fileManager: FileManager

    public init(extractor: TextExtractor = PlainTextExtractor(), maxDepth: Int = 8, fileManager: FileManager = .default) {
        self.extractor = extractor
        self.maxDepth = maxDepth
        self.fileManager = fileManager
    }

    /// Hidden files are left alone, except the few a person files with a project.
    public static func isVisible(_ name: String) -> Bool {
        if ignoredNames.contains(name) { return false }
        return !name.hasPrefix(".") || ItemKind.serviceNames.contains(name.lowercased())
    }

    /// A folder that must be treated as one piece.
    public static func isAtomic(directoryName: String, childNames: [String]) -> Bool {
        if packageExtensions.contains(Tokenizer.split(name: directoryName).ext) { return true }
        for child in childNames {
            if atomicMarkers.contains(child) { return true }
            if atomicChildExtensions.contains(Tokenizer.split(name: child).ext) { return true }
        }
        return false
    }

    public func scan(inboxes: [String], anchors: [String]) -> Snapshot {
        var nodes: [Node] = []
        var texts: [String: String] = [:]
        let anchorSet = Set(anchors)

        func walk(_ directory: String, depth: Int) {
            guard let names = try? fileManager.contentsOfDirectory(atPath: directory) else { return }
            for name in names.sorted() where FolderScanner.isVisible(name) {
                let path = Paths.join(directory, name)
                guard let attributes = try? fileManager.attributesOfItem(atPath: path),
                      let type = attributes[.type] as? FileAttributeType else { continue }
                let modified = attributes[.modificationDate] as? Date
                if type == .typeDirectory {
                    let childNames = (try? fileManager.contentsOfDirectory(atPath: path)) ?? []
                    let atomic = !anchorSet.contains(path)
                        && (FolderScanner.isAtomic(directoryName: name, childNames: childNames) || depth + 1 >= maxDepth)
                    nodes.append(Node(path: path, isDirectory: true, isAtomic: atomic, size: 0, modified: modified))
                    if !atomic { walk(path, depth: depth + 1) }
                } else if type == .typeRegular {
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    nodes.append(Node(path: path, isDirectory: false, isAtomic: false, size: size, modified: modified))
                    let ext = Tokenizer.split(name: name).ext
                    if let text = extractor.text(atPath: path, ext: ext, size: size) { texts[path] = text }
                }
                // Symbolic links and anything else are left where they are.
            }
        }

        var roots = inboxes
        for anchor in anchors where !inboxes.contains(where: { Paths.isInside(anchor, $0) }) {
            roots.append(anchor)
        }
        for root in roots {
            nodes.append(Node(path: root, isDirectory: true))
            walk(root, depth: 0)
        }
        return Snapshot(nodes: nodes, texts: texts)
    }
}
