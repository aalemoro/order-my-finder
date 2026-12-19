import Foundation

public enum Confidence: String, Codable, CaseIterable, Comparable {
    case low, medium, high

    var rank: Int {
        switch self {
        case .low: return 0
        case .medium: return 1
        case .high: return 2
        }
    }

    public static func < (a: Confidence, b: Confidence) -> Bool { a.rank < b.rank }
}

/// One folder an item could go to, with the evidence for it.
public struct Candidate: Equatable {
    public var folder: String
    public var score: Double
    /// Words the item shares with the folder, strongest first, as they appear in the item.
    public var sharedWords: [String]
    /// The file or subfolder already there that the item resembles most.
    public var similarTo: String?
    /// True when the score comes from a decision the person made before.
    public var remembered: Bool

    var hasEvidence: Bool { remembered || !sharedWords.isEmpty }
}

public struct Decision {
    /// Nil when the model is not sure enough to propose anything.
    public var destination: String?
    public var confidence: Confidence
    public var best: Candidate?
    public var alternatives: [String]
}

/// The model. It learns from the folders a person already has: every file that is
/// already filed is an example of "something like this lives here". Each folder gets a
/// profile (its name, what it holds, what its subfolders hold), features are weighted
/// by how rare they are across folders (TF-IDF), and an item goes to the folder it
/// resembles most. Decisions made by hand are remembered and outrank the profiles.
public struct Sorter {
    public struct Config {
        /// Messy places whose loose contents get sorted (Desktop, Downloads).
        public var inboxes: [String]
        /// The person's main folders. Items are sorted into these and their subfolders.
        public var anchors: [String]
        public var ignoredWords: Set<String>
        /// Paths the model must neither sort nor sort into (duplicates about to be removed).
        public var excluded: Set<String>

        public init(inboxes: [String], anchors: [String], ignoredWords: Set<String> = [], excluded: Set<String> = []) {
            self.inboxes = inboxes
            self.anchors = anchors
            self.ignoredWords = ignoredWords
            self.excluded = excluded
        }
    }

    // Thresholds tuned on the fixture in Tests/…/Fixtures/messy-desktop.json.
    static let highScore = 0.30
    static let highMargin = 0.08
    static let mediumScore = 0.18
    static let mediumMargin = 0.04
    /// A loose folder (one that is itself waiting to be sorted) receives a file only on strong evidence.
    static let looseScore = 0.45
    static let looseLead = 0.15
    /// A remembered decision speaks for an item only when the item is this close to the one decided.
    static let memorySimilarity = 0.6
    /// How much a word related in meaning counts, next to 1 for the word itself.
    static let neighborWeight = 0.5

    private let snapshot: Snapshot
    private let ignored: Set<String>
    private let mainFolders: [String]
    private let looseFolders: [String]
    private let mainSet: Set<String>
    private let looseSet: Set<String>
    private let fullVectors: [String: Vector]
    private let nameVectors: [String: Vector]
    private let childVectors: [String: [(path: String, vector: Vector)]]
    private let documentFrequency: [String: Int]
    private let folderCount: Double
    private let corrections: [(chosen: String, rejected: String?, vector: Vector)]
    private let neighbors: WordNeighbors?

    public init(snapshot: Snapshot, config: Config, memory: Memory = Memory(), neighbors: WordNeighbors? = nil) {
        var ignored = Set<String>()
        for word in config.ignoredWords.union(memory.ignoredWords) {
            for run in Tokenizer.runs(word) where !run.isDigits { ignored.insert(run.text) }
        }
        let excluded = config.excluded
        let anchorSet = Set(config.anchors)

        var own: [String: Vector] = [:]
        var full: [String: Vector] = [:]
        var kids: [String: [(path: String, vector: Vector)]] = [:]

        func build(_ directory: Node, into list: inout [String]) {
            list.append(directory.path)
            var vector = Vector()
            for (key, value) in Features.nameVector(name: directory.name, isDirectory: true, ignoring: ignored) {
                vector[key, default: 0] += 3 * value
            }
            let children = snapshot.children(of: directory.path).filter { !excluded.contains($0.path) }
            var sum = Vector()
            var childList: [(path: String, vector: Vector)] = []
            for child in children {
                let childVector = child.isDirectory
                    ? Features.nameVector(name: child.name, isDirectory: true, ignoring: ignored)
                    : Sorter.itemVector(child, snapshot: snapshot, ignored: ignored)
                childList.append((path: child.path, vector: childVector))
                for (key, value) in childVector { sum[key, default: 0] += value }
            }
            for (key, value) in sum { vector[key, default: 0] += log1p(value) }
            own[directory.path] = vector
            kids[directory.path] = childList

            var withDescendants = vector
            for child in children where child.isDirectory && !child.isAtomic {
                build(child, into: &list)
                for (key, value) in full[child.path] ?? [:] { withDescendants[key, default: 0] += 0.5 * value }
            }
            full[directory.path] = withDescendants
        }

        var main: [String] = []
        for anchor in config.anchors.sorted() {
            guard let node = snapshot.node(anchor), node.isDirectory, !excluded.contains(anchor) else { continue }
            build(node, into: &main)
        }
        var loose: [String] = []
        for inbox in config.inboxes.sorted() {
            for node in snapshot.children(of: inbox) {
                let sortable = node.isDirectory && !node.isAtomic && !anchorSet.contains(node.path)
                    && !excluded.contains(node.path)
                    && ItemKind.detect(name: node.name, isDirectory: true) == .regular
                guard sortable, !main.contains(node.path) else { continue }
                var below: [String] = []
                build(node, into: &below)
                loose.append(node.path)
            }
        }

        let candidates = main + loose
        var frequency: [String: Int] = [:]
        for folder in candidates {
            for key in (own[folder] ?? [:]).keys { frequency[key, default: 0] += 1 }
        }
        let count = Double(candidates.count)

        var fullWeighted: [String: Vector] = [:]
        var nameWeighted: [String: Vector] = [:]
        var childWeighted: [String: [(path: String, vector: Vector)]] = [:]
        for folder in candidates {
            fullWeighted[folder] = Sorter.weigh(full[folder] ?? [:], frequency, count)
            let name = Features.nameVector(name: Paths.name(folder), isDirectory: true, ignoring: ignored)
            nameWeighted[folder] = Sorter.weigh(name, frequency, count)
            childWeighted[folder] = (kids[folder] ?? []).map {
                (path: $0.path, vector: Sorter.weigh($0.vector, frequency, count))
            }
        }

        self.snapshot = snapshot
        self.neighbors = neighbors
        self.ignored = ignored
        self.mainFolders = main
        self.looseFolders = loose
        self.mainSet = Set(main)
        self.looseSet = Set(loose)
        self.fullVectors = fullWeighted
        self.nameVectors = nameWeighted
        self.childVectors = childWeighted
        self.documentFrequency = frequency
        self.folderCount = count
        self.corrections = memory.corrections.map {
            (chosen: $0.chosen, rejected: $0.rejected, vector: Sorter.weigh($0.features, frequency, count))
        }
    }

    /// The raw features of an item, as stored when a decision about it is remembered.
    public func features(of itemPath: String) -> Vector {
        guard let node = snapshot.node(itemPath) else { return [:] }
        return Sorter.itemVector(node, snapshot: snapshot, ignored: ignored)
    }

    /// Every folder the item could go to, best first.
    public func rank(_ itemPath: String) -> [Candidate] {
        guard let node = snapshot.node(itemPath) else { return [] }
        var raw = Sorter.itemVector(node, snapshot: snapshot, ignored: ignored)
        let parent = Paths.parent(itemPath)

        var surface = Tokenizer.surfaceForms(node.name)
        var extraText = snapshot.children(of: itemPath).map(\.name).joined(separator: " ")
        if let text = snapshot.texts[itemPath] { extraText += " " + String(text.prefix(20_000)) }
        for (key, value) in Tokenizer.surfaceForms(extraText) where surface[key] == nil { surface[key] = value }

        // A word no folder knows may still be close in meaning to one that a folder does know.
        // That adds weak evidence: enough to suggest a folder, rarely enough to move anything.
        if let neighbors {
            for (key, value) in raw where key.hasPrefix("w:") && !key.hasPrefix("w:#") && documentFrequency[key] == nil {
                let word = String(key.dropFirst(2))
                var added = 0
                for neighbor in neighbors.neighbors(of: surface[word] ?? word) where added < 3 {
                    let stem = Tokenizer.stem(neighbor.word.lowercased())
                    let neighborKey = "w:" + stem
                    guard documentFrequency[neighborKey] != nil, raw[neighborKey] == nil else { continue }
                    raw[neighborKey] = Sorter.neighborWeight * min(max(neighbor.strength, 0), 1) * value
                    surface[stem] = "\(surface[word] ?? word) ~ \(neighbor.word.lowercased())"
                    added += 1
                }
            }
        }
        let item = Sorter.weigh(raw, documentFrequency, folderCount)

        var out: [Candidate] = []
        for folder in mainFolders + looseFolders {
            if folder == itemPath || folder == parent || Paths.isInside(folder, itemPath) { continue }
            guard let full = fullVectors[folder] else { continue }

            let centroid = Features.cosine(item, full)
            let nameSimilarity = Features.cosine(item, nameVectors[folder] ?? [:])
            var bestChild = 0.0
            var similar: String?
            for child in childVectors[folder] ?? [] {
                let similarity = Features.cosine(item, child.vector)
                if similarity > bestChild {
                    bestChild = similarity
                    similar = child.path
                }
            }
            var score = 0.5 * max(nameSimilarity, bestChild) + 0.5 * centroid

            var remembered = false
            for correction in corrections where correction.chosen == folder || correction.rejected == folder {
                let similarity = Features.cosine(item, correction.vector)
                guard similarity >= Sorter.memorySimilarity else { continue }
                if correction.chosen == folder, similarity > score {
                    score = similarity
                    remembered = true
                }
                if correction.rejected == folder {
                    score -= 0.5 * similarity
                }
            }

            let sharedKeys = item.keys
                .filter { $0.hasPrefix("w:") && full[$0] != nil }
                .sorted { a, b in
                    let strengthA = (item[a] ?? 0) * (full[a] ?? 0)
                    let strengthB = (item[b] ?? 0) * (full[b] ?? 0)
                    return strengthA != strengthB ? strengthA > strengthB : a < b
                }
                .prefix(3)
            let shared: [String] = sharedKeys.map { key in
                let word = String(key.dropFirst(2))
                if word.hasPrefix("#") { return String(word.dropFirst()) }
                return surface[word] ?? word
            }
            out.append(Candidate(
                folder: folder, score: score, sharedWords: shared,
                similarTo: bestChild >= 0.25 ? similar : nil, remembered: remembered))
        }
        return out.sorted { $0.score != $1.score ? $0.score > $1.score : $0.folder < $1.folder }
    }

    /// Where the item should go, and how sure the model is.
    public func decide(_ itemPath: String) -> Decision {
        guard let node = snapshot.node(itemPath) else {
            return Decision(destination: nil, confidence: .low, best: nil, alternatives: [])
        }
        let ranked = rank(itemPath)
        let main = ranked.filter { !looseSet.contains($0.folder) }
        let loose = ranked.filter { looseSet.contains($0.folder) }
        let bestMain = main.first

        func alternatives(excluding chosen: String?) -> [String] {
            Array(main.filter { $0.folder != chosen && $0.score >= 0.10 }.prefix(3).map(\.folder))
        }

        // A file may join a loose folder (".Rhistory" next to the R project it came from),
        // but only when that is clearly better than every main folder.
        if !node.isDirectory, let bestLoose = loose.first, bestLoose.hasEvidence,
           bestLoose.score >= Sorter.looseScore,
           bestLoose.score - (bestMain?.score ?? 0) >= Sorter.looseLead {
            let runnerUp = max(loose.count > 1 ? loose[1].score : 0, bestMain?.score ?? 0)
            let confidence = Sorter.tier(score: bestLoose.score, rival: runnerUp, evidence: true)
            return Decision(
                destination: confidence == .low ? nil : bestLoose.folder, confidence: confidence,
                best: bestLoose, alternatives: alternatives(excluding: bestLoose.folder))
        }

        guard let best = bestMain else {
            return Decision(destination: nil, confidence: .low, best: nil, alternatives: [])
        }
        let rival = main.dropFirst().first { !Sorter.related($0.folder, best.folder) }
        var confidence = Sorter.tier(score: best.score, rival: rival?.score ?? 0, evidence: best.hasEvidence)
        var destination = best.folder

        // Torn between two subfolders of the same folder: propose the folder they share.
        if confidence == .low, let rival, best.hasEvidence, best.score >= Sorter.mediumScore {
            let shared = Paths.commonParent(best.folder, rival.folder)
            if mainSet.contains(shared), shared != Paths.parent(itemPath) {
                let outside = main.first { !Paths.isInside($0.folder, shared) }
                if Sorter.tier(score: best.score, rival: outside?.score ?? 0, evidence: true) != .low {
                    confidence = .medium
                    destination = shared
                }
            }
        }

        return Decision(
            destination: confidence == .low ? nil : destination, confidence: confidence,
            best: best, alternatives: alternatives(excluding: confidence == .low ? nil : destination))
    }

    // MARK: - Pieces

    static func tier(score: Double, rival: Double, evidence: Bool) -> Confidence {
        guard evidence else { return .low }
        if score >= highScore, score - rival >= highMargin { return .high }
        if score >= mediumScore, score - rival >= mediumMargin { return .medium }
        return .low
    }

    static func related(_ a: String, _ b: String) -> Bool {
        Paths.isInside(a, b) || Paths.isInside(b, a)
    }

    static func weigh(_ vector: Vector, _ frequency: [String: Int], _ count: Double) -> Vector {
        var out = Vector(minimumCapacity: vector.count)
        for (key, value) in vector {
            out[key] = value * log(1 + count / (1 + Double(frequency[key] ?? 0)))
        }
        return out
    }

    /// What an item is about: its name, plus the names inside it (a folder) or its text (a file).
    static func itemVector(_ node: Node, snapshot: Snapshot, ignored: Set<String>) -> Vector {
        var vector = Features.nameVector(name: node.name, isDirectory: node.isDirectory, ignoring: ignored)
        if node.isDirectory {
            var sum = Vector()
            for child in snapshot.children(of: node.path) {
                let childVector = Features.nameVector(
                    name: child.name, isDirectory: child.isDirectory, ignoring: ignored)
                for (key, value) in childVector { sum[key, default: 0] += value }
            }
            for (key, value) in sum { vector[key, default: 0] += 0.5 * log1p(value) }
        } else if let text = snapshot.texts[node.path] {
            for (key, value) in Features.contentVector(text: text, ignoring: ignored) {
                vector[key, default: 0] += value
            }
        }
        return vector
    }
}
