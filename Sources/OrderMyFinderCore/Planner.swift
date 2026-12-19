import Foundation

/// Why a proposal was made. Kept as data so the app can say it in any language.
public enum Reason: Codable, Equatable {
    /// The item resembles what is already in the destination.
    case matches(words: [String], similarTo: String?)
    /// The person decided this before, for this item or one very much like it.
    case remembered
    case habit(ItemKind)
    /// Travels with another item (`.RData` with its `.Rhistory`, a sidecar with its document).
    case companion(of: String)
    /// An archive lying next to the folder that was extracted from it.
    case archiveOfFolder(String)
    /// Byte-for-byte identical to the item that is kept.
    case duplicate(of: String)
    case temporaryFile
    /// A kind of item with no habit yet: the person is asked once.
    case needsHabit(ItemKind)
    case inProgress
    case uncertain
    /// One of several files in the same folder that share a word: gathered into a subfolder.
    case grouped(name: String, count: Int)
}

public struct Proposal: Codable, Equatable {
    public enum Action: Codable, Equatable {
        /// Move into this directory, keeping the name.
        case move(to: String)
        case trash
        case keep
    }

    public var item: String
    public var isDirectory: Bool
    public var kind: ItemKind
    public var action: Action
    public var confidence: Confidence
    public var reason: Reason
    /// Other folders the item could go to, for a "not there, here" menu.
    public var alternatives: [String]

    public init(
        item: String, isDirectory: Bool, kind: ItemKind, action: Action,
        confidence: Confidence, reason: Reason, alternatives: [String] = []
    ) {
        self.item = item
        self.isDirectory = isDirectory
        self.kind = kind
        self.action = action
        self.confidence = confidence
        self.reason = reason
        self.alternatives = alternatives
    }
}

public struct Plan: Codable, Equatable {
    public var proposals: [Proposal]

    public init(proposals: [Proposal]) { self.proposals = proposals }

    public func proposal(for item: String) -> Proposal? {
        proposals.first { $0.item == item }
    }

    /// What applying the plan would change, at or above a confidence.
    public func actionable(minimum: Confidence = .medium) -> [Proposal] {
        proposals.filter { $0.action != .keep && $0.confidence >= minimum }
    }
}

/// Turns a snapshot into a plan: one proposal for every loose item in the inboxes.
/// Nothing is changed on disk here.
public struct Planner {
    public var config: Sorter.Config
    public var memory: Memory
    public var neighbors: WordNeighbors?

    public init(config: Sorter.Config, memory: Memory = Memory(), neighbors: WordNeighbors? = nil) {
        self.config = config
        self.memory = memory
        self.neighbors = neighbors
    }

    public func plan(snapshot: Snapshot, duplicates: [DuplicateGroup] = []) -> Plan {
        var proposals: [Proposal] = []
        var removed = Set<String>()
        for group in duplicates {
            for path in group.remove where removed.insert(path).inserted {
                proposals.append(Proposal(
                    item: path, isDirectory: group.isDirectory, kind: .regular, action: .trash,
                    confidence: .high, reason: .duplicate(of: group.keep)))
            }
        }

        var sorterConfig = config
        sorterConfig.excluded = config.excluded.union(removed)
        let sorter = Sorter(snapshot: snapshot, config: sorterConfig, memory: memory, neighbors: neighbors)
        let anchors = Set(config.anchors)

        for inbox in config.inboxes {
            let items = snapshot.children(of: inbox).filter { node in
                !anchors.contains(node.path) && !removed.contains(node.path)
                    && !config.excluded.contains(node.path)
                    && !config.anchors.contains { Paths.isInside(inbox, $0) }
            }
            var decided: [String: Proposal] = [:]
            var scores: [String: Double] = [:]
            for node in items {
                let (proposal, score) = first(node, sorter: sorter)
                decided[node.path] = proposal
                scores[node.path] = score
            }
            adoptCompanions(items: items, decided: &decided, scores: scores)
            proposals.append(contentsOf: items.compactMap { decided[$0.path] })
        }
        return Plan(proposals: proposals)
    }

    // MARK: - One item on its own

    private func first(_ node: Node, sorter: Sorter) -> (Proposal, Double) {
        let kind = ItemKind.detect(name: node.name, isDirectory: node.isDirectory)
        func make(_ action: Proposal.Action, _ confidence: Confidence, _ reason: Reason, _ alternatives: [String] = []) -> Proposal {
            Proposal(
                item: node.path, isDirectory: node.isDirectory, kind: kind, action: action,
                confidence: confidence, reason: reason, alternatives: alternatives)
        }

        switch kind {
        case .partialDownload:
            return (make(.keep, .high, .inProgress), 0)
        case .temporary:
            return (make(.trash, .medium, .temporaryFile), 0)
        case .screenshot, .screenRecording, .installer:
            guard let habit = memory.habit(for: kind) else {
                return (make(.keep, .low, .needsHabit(kind)), 0)
            }
            switch habit.action {
            case .trash: return (make(.trash, .high, .habit(kind)), 0)
            case .move(let destination): return (make(.move(to: destination), .high, .habit(kind)), 0)
            case .leave: return (make(.keep, .high, .habit(kind)), 0)
            }
        case .regular, .service:
            let decision = sorter.decide(node.path)
            guard let destination = decision.destination, let best = decision.best else {
                return (make(.keep, .low, .uncertain, decision.alternatives), decision.best?.score ?? 0)
            }
            let reason: Reason = best.remembered
                ? .remembered
                : .matches(words: best.sharedWords, similarTo: best.similarTo)
            return (make(.move(to: destination), decision.confidence, reason, decision.alternatives), best.score)
        }
    }

    // MARK: - Items that travel together

    private func adoptCompanions(items: [Node], decided: inout [String: Proposal], scores: [String: Double]) {
        func isMove(_ proposal: Proposal?) -> String? {
            if case .move(let destination)? = proposal?.action { return destination }
            return nil
        }
        func isUndecided(_ proposal: Proposal?) -> Bool {
            proposal?.action == .keep && proposal?.reason == .uncertain
        }
        func follow(_ follower: Node, _ leader: Node, reason: Reason) {
            guard var proposal = decided[follower.path], let leaderProposal = decided[leader.path],
                  let destination = isMove(leaderProposal) else { return }
            proposal.action = .move(to: destination)
            proposal.confidence = leaderProposal.confidence
            proposal.reason = reason
            decided[follower.path] = proposal
        }
        func strongest(_ nodes: [Node]) -> Node? {
            nodes.filter { isMove(decided[$0.path]) != nil }.max { a, b in
                let ca = decided[a.path]?.confidence ?? .low, cb = decided[b.path]?.confidence ?? .low
                if ca != cb { return ca < cb }
                return (scores[a.path] ?? 0) < (scores[b.path] ?? 0)
            }
        }

        // Service files follow the one whose content says where it belongs.
        let services = items.filter { decided[$0.path]?.kind == .service }
        if let leader = strongest(services) {
            for node in services where node.path != leader.path && isUndecided(decided[node.path]) {
                follow(node, leader, reason: .companion(of: leader.path))
            }
        }

        // Files that share a stem ("scan.pdf", "scan.stcodes") stay together.
        var byStem: [String: [Node]] = [:]
        for node in items where !node.isDirectory && decided[node.path]?.kind == .regular {
            let stem = Tokenizer.split(name: node.name).stem.lowercased()
            if !stem.isEmpty { byStem[stem, default: []].append(node) }
        }
        for (_, group) in byStem where group.count > 1 {
            guard let leader = strongest(group) else { continue }
            for node in group where node.path != leader.path && isUndecided(decided[node.path]) {
                follow(node, leader, reason: .companion(of: leader.path))
            }
        }

        // An archive next to the folder extracted from it goes wherever that folder goes.
        let folders = Dictionary(
            items.filter(\.isDirectory).map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        for node in items where !node.isDirectory && ItemKind.isArchive(name: node.name) {
            let stem = Tokenizer.split(name: node.name).stem.lowercased()
            guard let folder = folders[stem], var proposal = decided[node.path] else { continue }
            if isMove(decided[folder.path]) != nil {
                follow(node, folder, reason: .archiveOfFolder(folder.path))
            } else {
                proposal.action = .keep
                proposal.confidence = .low
                proposal.reason = .archiveOfFolder(folder.path)
                decided[node.path] = proposal
            }
        }
    }
}
