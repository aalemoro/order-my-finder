import Foundation

/// Tidies the inside of one folder: loose files that belong in a subfolder it already
/// has are sent there, and files that share a distinctive word are gathered into a new
/// subfolder named after it. Subfolders themselves are never moved or renamed.
public struct InsideTidier {
    public var memory: Memory
    public var ignoredWords: Set<String>
    public var neighbors: WordNeighbors?
    /// A new subfolder is proposed only for at least this many files.
    public var minimumGroup: Int

    public init(memory: Memory = Memory(), ignoredWords: Set<String> = [], neighbors: WordNeighbors? = nil, minimumGroup: Int = 3) {
        self.memory = memory
        self.ignoredWords = ignoredWords
        self.neighbors = neighbors
        self.minimumGroup = minimumGroup
    }

    public func plan(folder: String, snapshot: Snapshot) -> Plan {
        guard let node = snapshot.node(folder), node.isDirectory, !node.isAtomic else { return Plan(proposals: []) }
        let children = snapshot.children(of: folder)
        let files = children.filter {
            !$0.isDirectory && ItemKind.detect(name: $0.name, isDirectory: false) == .regular
        }
        var proposals: [Proposal] = []
        var remaining: [Node] = []

        // 1. Files that clearly belong in a subfolder that already exists.
        let config = Sorter.Config(inboxes: [], anchors: [folder], ignoredWords: ignoredWords)
        let sorter = Sorter(snapshot: snapshot, config: config, memory: memory, neighbors: neighbors)
        for file in files {
            let decision = sorter.decide(file.path)
            if let destination = decision.destination, let best = decision.best, decision.confidence == .high {
                let reason: Reason = best.remembered ? .remembered : .matches(words: best.sharedWords, similarTo: best.similarTo)
                proposals.append(Proposal(
                    item: file.path, isDirectory: false, kind: .regular, action: .move(to: destination),
                    confidence: .high, reason: reason, alternatives: decision.alternatives))
            } else {
                remaining.append(file)
            }
        }

        // 2. Groups of files that share a word no other group claims.
        var ignored = Set<String>()
        for word in ignoredWords.union(memory.ignoredWords) {
            for run in Tokenizer.runs(word) where !run.isDigits { ignored.insert(run.text) }
        }
        let folderWords = Set(Tokenizer.words(Paths.name(folder), ignoring: ignored))
        func words(_ file: Node) -> [String] {
            let stem = Tokenizer.strippingCopySuffix(Tokenizer.split(name: file.name).stem)
            return Tokenizer.words(stem, ignoring: ignored).filter { !$0.hasPrefix("#") && !folderWords.contains($0) }
        }
        var wordsByFile: [String: [String]] = [:]
        for file in remaining { wordsByFile[file.path] = words(file) }

        while true {
            var filesByWord: [String: [Node]] = [:]
            for file in remaining {
                for word in Set(wordsByFile[file.path] ?? []) { filesByWord[word, default: []].append(file) }
            }
            // A word every file has says nothing about how to split them.
            let candidates = filesByWord.filter { $0.value.count >= minimumGroup && $0.value.count < files.count }
            guard let chosen = candidates.max(by: { a, b in
                if a.value.count != b.value.count { return a.value.count < b.value.count }
                if a.key.count != b.key.count { return a.key.count < b.key.count }
                return a.key > b.key
            }) else { break }

            let group = chosen.value
            let name = InsideTidier.groupName(for: group, words: wordsByFile, fallback: chosen.key)
            let existing = children.first { $0.isDirectory && !$0.isAtomic && $0.name.lowercased() == name.lowercased() }
            let destination = existing?.path ?? Paths.join(folder, name)
            for file in group {
                proposals.append(Proposal(
                    item: file.path, isDirectory: false, kind: .regular, action: .move(to: destination),
                    confidence: .medium, reason: .grouped(name: name, count: group.count)))
            }
            let taken = Set(group.map(\.path))
            remaining.removeAll { taken.contains($0.path) }
        }

        let order = Dictionary(files.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { a, _ in a })
        proposals.sort { (order[$0.item] ?? 0) < (order[$1.item] ?? 0) }
        return Plan(proposals: proposals)
    }

    /// The words every file of the group has, in the order and spelling of the first file:
    /// "Cover Letter" for three cover letters, "Invoice" for three invoices.
    static func groupName(for group: [Node], words: [String: [String]], fallback: String) -> String {
        // "invoice" becomes "Invoice"; "COI" and "iPhone" are left as written.
        func titled(_ word: String) -> String {
            word == word.lowercased() ? word.prefix(1).uppercased() + word.dropFirst() : word
        }
        guard let first = group.first else { return titled(fallback) }
        var shared = Set(words[first.path] ?? [])
        for file in group.dropFirst() { shared.formIntersection(words[file.path] ?? []) }
        let written = Tokenizer.writtenForms(Tokenizer.split(name: first.name).stem)
        var seen = Set<String>()
        var parts: [String] = []
        for word in words[first.path] ?? [] where shared.contains(word) && seen.insert(word).inserted {
            parts.append(titled(written[word] ?? word))
            if parts.count == 3 { break }
        }
        return parts.isEmpty ? titled(fallback) : parts.joined(separator: " ")
    }
}
