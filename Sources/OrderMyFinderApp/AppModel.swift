import AppKit
import Foundation
import OrderMyFinderCore
import SwiftUI

/// What the app remembers between launches. The same files the `omf` command uses.
struct SavedSettings: Codable {
    var inboxes: [String] = []
    var anchors: [String] = []
    var autoTidy: Bool?
}

struct KindCount: Identifiable {
    let kind: ItemKind
    let count: Int
    var id: String { kind.rawValue }
}

struct MoveGroup: Identifiable {
    let folder: String
    let items: [Proposal]
    var id: String { folder }
}

struct OfferedFolder {
    let path: String
    let suggested: Bool
}

/// The state of the window: the plan on screen and what the person did with it.
final class AppModel: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case plan, decide, duplicates, inside, habits, history

        var id: String { rawValue }

        var title: String {
            switch self {
            case .plan: return "Plan"
            case .decide: return "To decide"
            case .duplicates: return "Duplicates"
            case .inside: return "Inside a folder"
            case .habits: return "Habits"
            case .history: return "History"
            }
        }
    }

    @Published var section: Section = .plan
    @Published var settings = SavedSettings()
    @Published var memory = Memory()
    @Published var plan = Plan(proposals: [])
    /// Proposals the person unticked. Everything else on screen is carried out by "Tidy".
    @Published var unchecked: Set<String> = []
    @Published var isWorking = false
    @Published var hasLooked = false
    @Published var lastRun: Journal?
    @Published var notice: String?
    @Published var showsSetup = false
    @Published var insideFolder: String?
    @Published var insidePlan = Plan(proposals: [])

    let stateDirectory: String
    private var snapshot: Snapshot?
    private var timer: Timer?

    init(stateDirectory: String? = nil) {
        self.stateDirectory = stateDirectory ?? Paths.normalize("~/Library/Application Support/OrderMyFinder")
        load()
    }

    // MARK: - Stored state

    private var settingsPath: String { Paths.join(stateDirectory, "settings.json") }
    private var memoryPath: String { Paths.join(stateDirectory, "memory.json") }
    private var journalPath: String { Paths.join(stateDirectory, "last-run.json") }

    private func load() {
        if let data = FileManager.default.contents(atPath: settingsPath),
           let saved = try? JSONDecoder().decode(SavedSettings.self, from: data) {
            settings = saved
        }
        memory = (try? Memory.load(from: memoryPath)) ?? Memory()
        lastRun = try? Journal.load(from: journalPath)
        showsSetup = settings.inboxes.isEmpty || settings.anchors.isEmpty
    }

    private func saveSettings() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(atPath: stateDirectory, withIntermediateDirectories: true)
        try? encoder.encode(settings).write(to: URL(fileURLWithPath: settingsPath), options: .atomic)
    }

    private func saveMemory() {
        try? memory.save(to: memoryPath)
    }

    // MARK: - What is on screen

    var moves: [Proposal] {
        plan.proposals.filter {
            if case .move = $0.action { return true }
            return false
        }
    }

    var trash: [Proposal] { plan.proposals.filter { $0.action == .trash } }

    var duplicates: [Proposal] {
        trash.filter {
            if case .duplicate = $0.reason { return true }
            return false
        }
    }

    /// Items the model would not place, and archives waiting for their folder.
    var undecided: [Proposal] {
        plan.proposals.filter { proposal in
            guard proposal.action == .keep else { return false }
            if proposal.reason == .uncertain { return true }
            if case .archiveOfFolder = proposal.reason { return true }
            return false
        }
    }

    /// Kinds of item with no habit yet, and how many of each are waiting.
    var questions: [KindCount] {
        var counts: [ItemKind: Int] = [:]
        for proposal in plan.proposals {
            if case .needsHabit(let kind) = proposal.reason { counts[kind, default: 0] += 1 }
        }
        var out: [KindCount] = []
        for kind in ItemKind.allCases {
            if let count = counts[kind] { out.append(KindCount(kind: kind, count: count)) }
        }
        return out
    }

    /// Moves grouped by where they go.
    var groupedMoves: [MoveGroup] {
        AppModel.group(moves)
    }

    static func group(_ proposals: [Proposal]) -> [MoveGroup] {
        var groups: [String: [Proposal]] = [:]
        for proposal in proposals {
            guard case .move(let folder) = proposal.action else { continue }
            groups[folder, default: []].append(proposal)
        }
        return groups.keys.sorted().map { MoveGroup(folder: $0, items: groups[$0] ?? []) }
    }

    var selected: [Proposal] {
        (trash + moves).filter { !unchecked.contains($0.item) }
    }

    var selectedDuplicates: [Proposal] {
        duplicates.filter { !unchecked.contains($0.item) }
    }

    var selectedInside: [Proposal] {
        insidePlan.proposals.filter { !unchecked.contains($0.item) }
    }

    func isIncluded(_ item: String) -> Bool { !unchecked.contains(item) }

    func toggle(_ item: String) {
        if unchecked.contains(item) { unchecked.remove(item) } else { unchecked.insert(item) }
    }

    func count(for section: Section) -> Int {
        switch section {
        case .plan: return moves.count
        case .decide: return undecided.count + questions.reduce(0) { $0 + $1.count }
        case .duplicates: return duplicates.count
        case .inside, .habits, .history: return 0
        }
    }

    var planSummary: String {
        if settings.inboxes.isEmpty { return "Choose the places to tidy to begin." }
        if isWorking && !hasLooked { return "Reading your folders." }
        let toMove = moves.count
        let toTrash = trash.count
        let waiting = count(for: .decide)
        if toMove == 0 && toTrash == 0 {
            return waiting == 0 ? "Nothing is out of place." : "Nothing to move yet. \(waiting) waiting for you in To decide."
        }
        var parts = ["\(toMove) to move"]
        if toTrash > 0 { parts.append("\(toTrash) for the Trash") }
        if waiting > 0 { parts.append("\(waiting) to decide") }
        return parts.joined(separator: ", ") + "."
    }

    /// A path as a person would say it: "Desktop/Bocconi/Exams".
    func show(_ path: String) -> String {
        var roots = Set(settings.inboxes.map(Paths.parent))
        roots.insert(NSHomeDirectory())
        return Paths.display(path, relativeTo: Array(roots))
    }

    func explain(_ reason: Reason) -> String {
        switch reason {
        case .matches(let words, let similarTo):
            if let similarTo { return "like \(Paths.name(similarTo))" }
            if !words.isEmpty { return "shares " + words.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ") }
            return "resembles what is there"
        case .remembered: return "you decided this"
        case .habit: return "your habit"
        case .companion(let leader): return "goes with \(Paths.name(leader))"
        case .archiveOfFolder(let folder): return "archive of the folder \(Paths.name(folder))"
        case .duplicate(let kept): return "identical to \(show(kept))"
        case .temporaryFile: return "left behind by a program"
        case .needsHabit: return "no habit yet"
        case .inProgress: return "still downloading"
        case .uncertain: return "not sure where this belongs"
        case .grouped(let name, let count): return "one of \(count) about \u{201C}\(name)\u{201D}"
        }
    }

    // MARK: - Looking

    static func makePlan(settings: SavedSettings, memory: Memory) -> (Plan, Snapshot) {
        let extractor = DocumentTextExtractor(always: Set(settings.inboxes))
        let snapshot = FolderScanner(extractor: extractor).scan(inboxes: settings.inboxes, anchors: settings.anchors)
        let duplicates = DuplicateFinder().find(inboxes: settings.inboxes, anchors: settings.anchors)
        let config = Sorter.Config(inboxes: settings.inboxes, anchors: settings.anchors)
        let planner = Planner(config: config, memory: memory, neighbors: SystemWordNeighbors.shared)
        return (planner.plan(snapshot: snapshot, duplicates: duplicates), snapshot)
    }

    /// Reads the folders again, off the main thread.
    func look() {
        guard !settings.inboxes.isEmpty, !settings.anchors.isEmpty, !isWorking else { return }
        isWorking = true
        let settings = self.settings
        let memory = self.memory
        DispatchQueue.global(qos: .userInitiated).async {
            let (plan, snapshot) = AppModel.makePlan(settings: settings, memory: memory)
            DispatchQueue.main.async {
                self.accept(plan, snapshot)
            }
        }
    }

    /// The same, waiting for the result. Used when rendering the screenshots.
    func lookNow() {
        let (plan, snapshot) = AppModel.makePlan(settings: settings, memory: memory)
        accept(plan, snapshot)
    }

    private func accept(_ plan: Plan, _ snapshot: Snapshot) {
        self.plan = plan
        self.snapshot = snapshot
        let present = Set(plan.proposals.map(\.item))
        unchecked = unchecked.filter { present.contains($0) }
        isWorking = false
        hasLooked = true
    }

    // MARK: - Deciding

    /// The person says where an item goes. The plan changes now, and the model remembers.
    func choose(_ folder: String, for item: String) {
        guard let index = plan.proposals.firstIndex(where: { $0.item == item }) else { return }
        var previous: String?
        if case .move(let directory) = plan.proposals[index].action { previous = directory }
        if let snapshot {
            let config = Sorter.Config(inboxes: settings.inboxes, anchors: settings.anchors)
            let features = Sorter(snapshot: snapshot, config: config, memory: memory).features(of: item)
            if !features.isEmpty {
                memory.learn(features: features, chosen: folder, rejected: previous == folder ? nil : previous)
                saveMemory()
            }
        }
        plan.proposals[index].action = .move(to: folder)
        plan.proposals[index].confidence = .high
        plan.proposals[index].reason = .remembered
        unchecked.remove(item)
    }

    func chooseFolder(for item: String) {
        if let folder = AppModel.pickFolder(message: "Where does \(Paths.name(item)) belong?") {
            choose(folder, for: item)
        }
    }

    static func pickFolder(message: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.message = message
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Paths.normalize(url.path)
    }

    func habit(for kind: ItemKind) -> Habit? { memory.habit(for: kind) }

    func setHabit(_ kind: ItemKind, _ action: Habit.Action) {
        memory.setHabit(Habit(kind: kind, action: action))
        saveMemory()
        look()
    }

    func clearHabit(_ kind: ItemKind) {
        memory.habits.removeAll { $0.kind == kind }
        saveMemory()
        look()
    }

    func setIgnoredWords(_ text: String) {
        memory.ignoredWords = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        saveMemory()
        look()
    }

    // MARK: - Doing and undoing

    var tidyTitle: String {
        let count = selected.count
        return count == 1 ? "Tidy 1 item" : "Tidy \(count) items"
    }

    func tidy() {
        run(selected)
        look()
    }

    func tidyDuplicates() {
        run(selectedDuplicates)
        look()
    }

    func tidyInside() {
        run(selectedInside)
        if let folder = insideFolder { lookInside(folder) }
    }

    private func run(_ proposals: [Proposal]) {
        guard !proposals.isEmpty else { return }
        let (journal, skipped) = Executor().apply(proposals)
        lastRun = journal
        try? journal.save(to: journalPath)
        let moved = journal.steps.filter { $0.kind == .move }.count
        let trashed = journal.steps.filter { $0.kind == .trash }.count
        var parts: [String] = []
        if moved > 0 { parts.append("Moved \(moved)") }
        if trashed > 0 { parts.append("\(trashed) in the Trash") }
        if !skipped.isEmpty { parts.append("\(skipped.count) skipped") }
        notice = parts.isEmpty ? "Nothing was changed." : parts.joined(separator: ", ") + ". You can undo this in History."
    }

    func undo() {
        guard let journal = lastRun else { return }
        let skipped = Executor().undo(journal)
        let total = journal.steps.filter { $0.kind != .createFolder }.count
        lastRun = nil
        try? FileManager.default.removeItem(atPath: journalPath)
        notice = skipped.isEmpty
            ? "Put back \(total) item\(total == 1 ? "" : "s")."
            : "Put back \(total - skipped.count) of \(total). The rest had moved or been renamed since."
        look()
    }

    // MARK: - Inside a folder

    func lookInside(_ folder: String) {
        insideFolder = folder
        let extractor = DocumentTextExtractor(always: [])
        let snapshot = FolderScanner(extractor: extractor).scan(inboxes: [], anchors: [folder])
        insidePlan = InsideTidier(memory: memory, neighbors: SystemWordNeighbors.shared).plan(folder: folder, snapshot: snapshot)
    }

    // MARK: - Setup

    /// Folders lying in the chosen places, with a guess at which are the main ones:
    /// those that already have folders inside them.
    static func foldersToOffer(in inboxes: [String]) -> [OfferedFolder] {
        let manager = FileManager.default
        var out: [OfferedFolder] = []
        for inbox in inboxes {
            let names = ((try? manager.contentsOfDirectory(atPath: inbox)) ?? []).sorted()
            for name in names where FolderScanner.isVisible(name) && !name.hasPrefix(".") {
                let path = Paths.join(inbox, name)
                var isDirectory: ObjCBool = false
                guard manager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
                let children = (try? manager.contentsOfDirectory(atPath: path)) ?? []
                if FolderScanner.isAtomic(directoryName: name, childNames: children) { continue }
                let hasFolders = children.contains { child in
                    var childIsDirectory: ObjCBool = false
                    return !child.hasPrefix(".")
                        && manager.fileExists(atPath: Paths.join(path, child), isDirectory: &childIsDirectory)
                        && childIsDirectory.boolValue
                }
                let suggested = hasFolders && !Tokenizer.hasCopySuffix(name, isDirectory: true)
                out.append(OfferedFolder(path: path, suggested: suggested))
            }
        }
        return out
    }

    func finishSetup(inboxes: [String], anchors: [String]) {
        settings.inboxes = inboxes
        settings.anchors = anchors
        saveSettings()
        if memory.ignoredWords.isEmpty {
            // The owner's own name is on half their files and says nothing about where they go.
            let name = NSFullUserName()
            if !name.isEmpty { memory.ignoredWords = [name] }
            saveMemory()
        }
        showsSetup = false
        look()
    }

    // MARK: - Keeping tidy while the app is open

    var autoTidy: Bool { settings.autoTidy ?? false }

    func setAutoTidy(_ on: Bool) {
        settings.autoTidy = on
        saveSettings()
        startTimer()
    }

    func startTimer() {
        timer?.invalidate()
        timer = nil
        guard autoTidy else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            self?.tidyQuietly()
        }
    }

    /// Only the moves the model is sure of, and only for files that have sat untouched
    /// for ten minutes. Nothing goes to the Trash this way.
    private func tidyQuietly() {
        guard !isWorking, !showsSetup else { return }
        isWorking = true
        let settings = self.settings
        let memory = self.memory
        DispatchQueue.global(qos: .utility).async {
            let (plan, snapshot) = AppModel.makePlan(settings: settings, memory: memory)
            let cutoff = Date().addingTimeInterval(-600)
            let sure = plan.proposals.filter { proposal in
                guard case .move = proposal.action, proposal.confidence == .high else { return false }
                switch proposal.reason {
                case .matches, .remembered, .companion: break
                default: return false
                }
                let modified = snapshot.node(proposal.item)?.modified ?? Date()
                return modified < cutoff
            }
            DispatchQueue.main.async {
                self.accept(plan, snapshot)
                if !sure.isEmpty {
                    self.run(sure)
                    self.look()
                }
            }
        }
    }
}
