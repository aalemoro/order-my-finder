import Foundation

/// Copies with identical content. `keep` stays; everything in `remove` can go to the Trash.
public struct DuplicateGroup: Codable, Equatable {
    public var keep: String
    public var remove: [String]
    public var isDirectory: Bool
    /// The size of one copy.
    public var bytes: Int64
}

/// Finds duplicates by content, never by name: `AOS.pdf` and `AOS 2.pdf` are duplicates
/// only if every byte is the same.
///
/// Only loose items (files and folders lying directly in an inbox) are ever proposed for
/// removal. A copy inside a folder is part of that folder and is left alone, though it
/// can be the one that is kept.
public struct DuplicateFinder {
    public var fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    private struct FileRecord {
        var path: String
        var size: Int64
        var modified: Date
        /// Inside a hidden folder, or hidden itself: never a candidate at file level.
        var hidden: Bool
    }

    private struct Signature: Hashable {
        var files: Int
        var bytes: Int64
    }

    public func find(inboxes: [String], anchors: [String]) -> [DuplicateGroup] {
        var files: [FileRecord] = []
        var signatures: [String: Signature] = [:]

        func walk(_ directory: String, hidden: Bool) -> Signature {
            var total = Signature(files: 0, bytes: 0)
            let names = (try? fileManager.contentsOfDirectory(atPath: directory)) ?? []
            for name in names.sorted() where !FolderScanner.ignoredNames.contains(name) {
                let path = Paths.join(directory, name)
                guard let attributes = try? fileManager.attributesOfItem(atPath: path),
                      let type = attributes[.type] as? FileAttributeType else { continue }
                let childHidden = hidden || !FolderScanner.isVisible(name)
                if type == .typeDirectory {
                    let below = walk(path, hidden: childHidden)
                    signatures[path] = below
                    total.files += below.files
                    total.bytes += below.bytes
                } else if type == .typeRegular {
                    let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                    let modified = (attributes[.modificationDate] as? Date) ?? .distantPast
                    files.append(FileRecord(path: path, size: size, modified: modified, hidden: childHidden))
                    total.files += 1
                    total.bytes += size
                }
            }
            return total
        }

        var roots = inboxes
        for anchor in anchors where !inboxes.contains(where: { Paths.isInside(anchor, $0) }) {
            roots.append(anchor)
        }
        for root in roots { _ = walk(root, hidden: false) }

        let anchorSet = Set(anchors)
        func isLoose(_ path: String) -> Bool {
            inboxes.contains(Paths.parent(path)) && !anchorSet.contains(path) && FolderScanner.isVisible(Paths.name(path))
        }
        func underAnchor(_ path: String) -> Bool {
            anchors.contains { Paths.isInside(path, $0) }
        }

        var fileHashes: [String: String?] = [:]
        func hash(_ path: String) -> String? {
            if let known = fileHashes[path] { return known }
            let value = Fingerprint.ofFile(atPath: path)
            fileHashes[path] = value
            return value
        }

        var folderDigests: [String: String?] = [:]
        func digest(_ directory: String) -> String? {
            if let known = folderDigests[directory] { return known }
            var lines: [String] = []
            var readable = true
            for record in files where Paths.isInside(record.path, directory) {
                guard let fingerprint = hash(record.path) else {
                    readable = false
                    break
                }
                lines.append(String(record.path.dropFirst(directory.count + 1)) + "\u{0}" + fingerprint)
            }
            let value: String? = readable ? Fingerprint.of(Array(lines.sorted().joined(separator: "\n").utf8)) : nil
            folderDigests[directory] = value
            return value
        }

        var groups: [DuplicateGroup] = []

        // Folders first: a folder that is a copy of another is one finding, not one per file.
        var bySignature: [Signature: [String]] = [:]
        for (path, signature) in signatures where signature.files > 0 {
            bySignature[signature, default: []].append(path)
        }
        var groupedFolders = Set<String>()
        for folder in signatures.keys.sorted() where isLoose(folder) && !groupedFolders.contains(folder) {
            guard let signature = signatures[folder], signature.files > 0 else { continue }
            let peers = (bySignature[signature] ?? []).filter {
                $0 != folder && !Paths.isInside($0, folder) && !Paths.isInside(folder, $0)
            }
            guard !peers.isEmpty, let own = digest(folder) else { continue }
            let same = peers.filter { digest($0) == own }.sorted()
            guard !same.isEmpty else { continue }
            let members = [folder] + same
            groupedFolders.formUnion(members)
            let keep = members.min { a, b in
                DuplicateFinder.preferred(
                    a, over: b, underAnchor: underAnchor, isLoose: isLoose, isDirectory: true, modified: { _ in .distantPast })
            } ?? folder
            let remove = members.filter { $0 != keep && isLoose($0) }
            if !remove.isEmpty {
                groups.append(DuplicateGroup(keep: keep, remove: remove, isDirectory: true, bytes: signature.bytes))
            }
        }

        // Then single files, leaving out everything inside a folder already reported.
        let usable = files.filter { record in
            record.size > 0 && !record.hidden && !groupedFolders.contains { Paths.isInside(record.path, $0) }
        }
        var bySize: [Int64: [FileRecord]] = [:]
        for record in usable { bySize[record.size, default: []].append(record) }
        let modifiedByPath = Dictionary(usable.map { ($0.path, $0.modified) }, uniquingKeysWith: { a, _ in a })
        var groupedFiles = Set<String>()
        for record in usable.sorted(by: { $0.path < $1.path }) where isLoose(record.path) && !groupedFiles.contains(record.path) {
            let peers = (bySize[record.size] ?? []).filter { $0.path != record.path }
            guard !peers.isEmpty, let own = hash(record.path) else { continue }
            let same = peers.filter { hash($0.path) == own }.map(\.path).sorted()
            guard !same.isEmpty else { continue }
            let members = [record.path] + same
            groupedFiles.formUnion(members)
            let keep = members.min { a, b in
                DuplicateFinder.preferred(
                    a, over: b, underAnchor: underAnchor, isLoose: isLoose, isDirectory: false,
                    modified: { modifiedByPath[$0] ?? .distantPast })
            } ?? record.path
            let remove = members.filter { $0 != keep && isLoose($0) }
            if !remove.isEmpty {
                groups.append(DuplicateGroup(keep: keep, remove: remove, isDirectory: false, bytes: record.size))
            }
        }
        return groups
    }

    /// Which of two identical copies to keep: one already filed in a main folder, then one
    /// inside any folder, then the one without a "copy" suffix, the shorter name, the older file.
    static func preferred(
        _ a: String, over b: String,
        underAnchor: (String) -> Bool, isLoose: (String) -> Bool, isDirectory: Bool,
        modified: (String) -> Date
    ) -> Bool {
        let anchoredA = underAnchor(a), anchoredB = underAnchor(b)
        if anchoredA != anchoredB { return anchoredA }
        let looseA = isLoose(a), looseB = isLoose(b)
        if looseA != looseB { return !looseA }
        let copyA = Tokenizer.hasCopySuffix(Paths.name(a), isDirectory: isDirectory)
        let copyB = Tokenizer.hasCopySuffix(Paths.name(b), isDirectory: isDirectory)
        if copyA != copyB { return !copyA }
        let lengthA = Paths.name(a).count, lengthB = Paths.name(b).count
        if lengthA != lengthB { return lengthA < lengthB }
        let dateA = modified(a), dateB = modified(b)
        if dateA != dateB { return dateA < dateB }
        return a < b
    }
}
