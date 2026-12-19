import Foundation

/// Where removed items go. Nothing is ever deleted outright.
public protocol TrashCan {
    /// Moves the item to the trash and returns where it ended up, when that is known.
    func trash(_ path: String) throws -> String?
}

public enum ExecutorError: Error, Equatable {
    case trashUnavailable
}

/// The Trash of the Mac. Items can be put back from Finder.
public struct SystemTrash: TrashCan {
    public init() {}

    public func trash(_ path: String) throws -> String? {
        #if os(macOS)
        var result: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &result)
        return result?.path
        #else
        throw ExecutorError.trashUnavailable
        #endif
    }
}

/// A folder used as a trash: for tests, and for trying the tool without touching the real Trash.
public struct FolderTrash: TrashCan {
    public var directory: String

    public init(directory: String) {
        self.directory = directory
    }

    public func trash(_ path: String) throws -> String? {
        let manager = FileManager.default
        try manager.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let target = Executor.freeName(in: directory, for: Paths.name(path), isDirectory: false, fileManager: manager)
        try manager.moveItem(atPath: path, toPath: target)
        return target
    }
}

/// The record of one run, enough to put everything back.
public struct Journal: Codable, Equatable {
    public struct Step: Codable, Equatable {
        public enum Kind: String, Codable {
            case move, trash, createFolder
        }

        public var kind: Kind
        public var from: String
        /// Where the item is now. Nil for a trashed item whose new location is unknown.
        public var to: String?
    }

    public var date: Date
    public var steps: [Step]

    public init(date: Date = Date(), steps: [Step] = []) {
        self.date = date
        self.steps = steps
    }

    public static func load(from path: String) throws -> Journal {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Journal.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    }

    public func save(to path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(atPath: Paths.parent(path), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

/// Something that was not done, and why.
public struct Skipped: Equatable {
    public var item: String
    public var why: String
}

/// Carries out proposals. It never overwrites and never deletes: an item either moves
/// to a free name in its destination or goes to the trash, and every step is journaled.
public struct Executor {
    public var trash: TrashCan
    public var fileManager: FileManager

    public init(trash: TrashCan = SystemTrash(), fileManager: FileManager = .default) {
        self.trash = trash
        self.fileManager = fileManager
    }

    public func apply(_ proposals: [Proposal]) -> (journal: Journal, skipped: [Skipped]) {
        var journal = Journal()
        var skipped: [Skipped] = []

        // Trash first, then files, then folders: a file headed for a loose folder must
        // arrive before that folder itself moves.
        func order(_ proposal: Proposal) -> Int {
            switch proposal.action {
            case .trash: return 0
            case .move: return proposal.isDirectory ? 2 : 1
            case .keep: return 3
            }
        }
        let ordered = proposals.enumerated().sorted { a, b in
            let oa = order(a.element), ob = order(b.element)
            return oa != ob ? oa < ob : a.offset < b.offset
        }.map(\.element)

        for proposal in ordered {
            guard fileManager.fileExists(atPath: proposal.item) else {
                if proposal.action != .keep { skipped.append(Skipped(item: proposal.item, why: "no longer there")) }
                continue
            }
            switch proposal.action {
            case .keep:
                continue
            case .trash:
                do {
                    let destination = try trash.trash(proposal.item)
                    journal.steps.append(Journal.Step(kind: .trash, from: proposal.item, to: destination))
                } catch {
                    skipped.append(Skipped(item: proposal.item, why: "could not be moved to the trash: \(error)"))
                }
            case .move(let directory):
                if Paths.isInside(directory, proposal.item) {
                    skipped.append(Skipped(item: proposal.item, why: "cannot move a folder into itself"))
                    continue
                }
                do {
                    var isDirectory: ObjCBool = false
                    if !fileManager.fileExists(atPath: directory, isDirectory: &isDirectory) {
                        try fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)
                        journal.steps.append(Journal.Step(kind: .createFolder, from: directory, to: directory))
                    } else if !isDirectory.boolValue {
                        skipped.append(Skipped(item: proposal.item, why: "the destination is not a folder"))
                        continue
                    }
                    let target = Executor.freeName(
                        in: directory, for: Paths.name(proposal.item), isDirectory: proposal.isDirectory,
                        fileManager: fileManager)
                    try fileManager.moveItem(atPath: proposal.item, toPath: target)
                    journal.steps.append(Journal.Step(kind: .move, from: proposal.item, to: target))
                } catch {
                    skipped.append(Skipped(item: proposal.item, why: "could not be moved: \(error)"))
                }
            }
        }
        return (journal, skipped)
    }

    /// Puts back everything a run did, last step first.
    public func undo(_ journal: Journal) -> [Skipped] {
        var skipped: [Skipped] = []
        for step in journal.steps.reversed() {
            switch step.kind {
            case .createFolder:
                if let contents = try? fileManager.contentsOfDirectory(atPath: step.from),
                   contents.allSatisfy({ FolderScanner.ignoredNames.contains($0) }) {
                    try? fileManager.removeItem(atPath: step.from)
                }
            case .move, .trash:
                guard let current = step.to else {
                    skipped.append(Skipped(item: step.from, why: "it is in the Trash: put it back from there"))
                    continue
                }
                guard fileManager.fileExists(atPath: current) else {
                    skipped.append(Skipped(item: step.from, why: "it is no longer where it was moved to"))
                    continue
                }
                guard !fileManager.fileExists(atPath: step.from) else {
                    skipped.append(Skipped(item: step.from, why: "something else now has its old name"))
                    continue
                }
                do {
                    try fileManager.createDirectory(atPath: Paths.parent(step.from), withIntermediateDirectories: true)
                    try fileManager.moveItem(atPath: current, toPath: step.from)
                } catch {
                    skipped.append(Skipped(item: step.from, why: "could not be put back: \(error)"))
                }
            }
        }
        return skipped
    }

    /// A path in `directory` for `name` that is not taken: "report.pdf", then "report 2.pdf", …
    static func freeName(in directory: String, for name: String, isDirectory: Bool, fileManager: FileManager) -> String {
        let first = Paths.join(directory, name)
        if !fileManager.fileExists(atPath: first) { return first }
        let parts = isDirectory ? (stem: name, ext: "") : Tokenizer.split(name: name)
        let originalExtension = parts.ext.isEmpty ? "" : String(name.suffix(parts.ext.count + 1))
        let stem = parts.stem.isEmpty ? name : parts.stem
        let suffix = parts.stem.isEmpty ? "" : originalExtension
        var counter = 2
        while true {
            let candidate = Paths.join(directory, "\(stem) \(counter)\(suffix)")
            if !fileManager.fileExists(atPath: candidate) { return candidate }
            counter += 1
        }
    }
}
