import Foundation
import OrderMyFinderCore

// omf: the Order My Finder engine from the command line.
// `omf plan` changes nothing; `omf apply --yes` moves files and can be undone with `omf undo`.

struct Settings: Codable {
    var inboxes: [String] = []
    var anchors: [String] = []
}

struct Arguments {
    var command = "help"
    var positional: [String] = []
    var inboxes: [String] = []
    var anchors: [String] = []
    var ignoredWords: [String] = []
    var state: String
    var json = false
    var yes = false
    var minimum: Confidence = .high
    var trashDirectory: String?
}

let usage = """
omf - tidy the Desktop, Downloads and Documents by learning the folders you already have

  omf setup --inbox DIR ... --into DIR ... [--ignore-word WORD ...]
        Remember which places are messy (--inbox) and which are your main folders (--into).
  omf plan [--json]
        Show what would happen. Changes nothing.
  omf apply --yes [--min-confidence high|medium] [--trash-dir DIR]
        Carry out the plan. Nothing is overwritten or deleted; removed items go to the Trash.
  omf undo
        Put back everything the last apply did.
  omf duplicates
        List loose files and folders that are byte-for-byte copies of something else.
  omf inside FOLDER [--yes]
        Tidy the inside of one folder: file loose files into its subfolders, and gather
        files that share a word into a new subfolder. Without --yes it only shows the plan.
  omf learn ITEM FOLDER
        Remember that ITEM belongs in FOLDER. Similar items will follow.
  omf habit KIND trash|leave|move:FOLDER
        Decide once what happens to a kind of item: screenshot, screenRecording, installer.

  --state DIR   where settings, memory and the undo journal are kept
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("omf: " + message + "\n").utf8))
    exit(1)
}

func defaultState() -> String {
    #if os(macOS)
    return Paths.normalize("~/Library/Application Support/OrderMyFinder")
    #else
    return Paths.normalize("~/.order-my-finder")
    #endif
}

func parse(_ raw: [String]) -> Arguments {
    var arguments = Arguments(state: defaultState())
    var rest = raw[...]
    if let first = rest.first, !first.hasPrefix("-") {
        arguments.command = first
        rest = rest.dropFirst()
    }
    func value(_ flag: String) -> String {
        guard let next = rest.first else { fail("\(flag) needs a value") }
        rest = rest.dropFirst()
        return next
    }
    while let argument = rest.first {
        rest = rest.dropFirst()
        switch argument {
        case "--inbox": arguments.inboxes.append(Paths.normalize(value(argument)))
        case "--into": arguments.anchors.append(Paths.normalize(value(argument)))
        case "--ignore-word": arguments.ignoredWords.append(value(argument))
        case "--state": arguments.state = Paths.normalize(value(argument))
        case "--trash-dir": arguments.trashDirectory = Paths.normalize(value(argument))
        case "--min-confidence":
            guard let confidence = Confidence(rawValue: value(argument)) else { fail("--min-confidence takes high or medium") }
            arguments.minimum = confidence
        case "--json": arguments.json = true
        case "--yes": arguments.yes = true
        case "-h", "--help": arguments.command = "help"
        default:
            if argument.hasPrefix("-") { fail("unknown option \(argument)") }
            arguments.positional.append(argument)
        }
    }
    return arguments
}

let arguments = parse(Array(CommandLine.arguments.dropFirst()))
let settingsPath = Paths.join(arguments.state, "settings.json")
let memoryPath = Paths.join(arguments.state, "memory.json")
let journalPath = Paths.join(arguments.state, "last-run.json")

func loadSettings() -> Settings {
    var settings = Settings()
    if let data = FileManager.default.contents(atPath: settingsPath),
       let saved = try? JSONDecoder().decode(Settings.self, from: data) {
        settings = saved
    }
    if !arguments.inboxes.isEmpty { settings.inboxes = arguments.inboxes }
    if !arguments.anchors.isEmpty { settings.anchors = arguments.anchors }
    return settings
}

func loadMemory() -> Memory {
    do { return try Memory.load(from: memoryPath) } catch { fail("cannot read \(memoryPath): \(error)") }
}

func saveMemory(_ memory: Memory) {
    do { try memory.save(to: memoryPath) } catch { fail("cannot write \(memoryPath): \(error)") }
}

func ready() -> (Settings, Memory) {
    let settings = loadSettings()
    if settings.inboxes.isEmpty || settings.anchors.isEmpty {
        fail("say which folders to use first: omf setup --inbox ~/Desktop --into ~/Desktop/University ...")
    }
    return (settings, loadMemory())
}

func makePlan(_ settings: Settings, _ memory: Memory) -> (Plan, Snapshot) {
    let snapshot = FolderScanner().scan(inboxes: settings.inboxes, anchors: settings.anchors)
    let duplicates = DuplicateFinder().find(inboxes: settings.inboxes, anchors: settings.anchors)
    let config = Sorter.Config(inboxes: settings.inboxes, anchors: settings.anchors)
    return (Planner(config: config, memory: memory).plan(snapshot: snapshot, duplicates: duplicates), snapshot)
}

func displayRoots(_ settings: Settings) -> [String] {
    Array(Set(settings.inboxes.map(Paths.parent)))
}

switch arguments.command {
case "help":
    print(usage)

case "setup":
    if arguments.inboxes.isEmpty || arguments.anchors.isEmpty { fail("setup needs at least one --inbox and one --into") }
    for path in arguments.inboxes + arguments.anchors {
        var isDirectory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) || !isDirectory.boolValue {
            fail("not a folder: \(path)")
        }
    }
    let settings = Settings(inboxes: arguments.inboxes, anchors: arguments.anchors)
    var memory = loadMemory()
    // The owner's own name is on half their files and says nothing about where they go.
    let words = arguments.ignoredWords.isEmpty ? [NSFullUserName()] : arguments.ignoredWords
    memory.ignoredWords = Array(Set(memory.ignoredWords + words.filter { !$0.isEmpty })).sorted()
    do {
        try FileManager.default.createDirectory(atPath: arguments.state, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: URL(fileURLWithPath: settingsPath), options: .atomic)
    } catch {
        fail("cannot write \(settingsPath): \(error)")
    }
    saveMemory(memory)
    print("Sorting \(settings.inboxes.count) place(s) into \(settings.anchors.count) main folder(s).")
    print("Ignoring the words: \(memory.ignoredWords.joined(separator: ", "))")
    print("Next: omf plan")

case "plan":
    let (settings, memory) = ready()
    let (plan, _) = makePlan(settings, memory)
    if arguments.json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(plan) else { fail("cannot encode the plan") }
        print(String(decoding: data, as: UTF8.self))
    } else {
        print(PlanText.render(plan, roots: displayRoots(settings)))
    }

case "apply":
    let (settings, memory) = ready()
    let (plan, _) = makePlan(settings, memory)
    let chosen = plan.actionable(minimum: arguments.minimum)
    if !arguments.yes {
        print(PlanText.render(Plan(proposals: chosen), roots: displayRoots(settings)))
        print("\nNothing was changed. Run again with --yes to do this.")
        break
    }
    let trash: TrashCan
    if let directory = arguments.trashDirectory { trash = FolderTrash(directory: directory) } else { trash = SystemTrash() }
    let (journal, skipped) = Executor(trash: trash).apply(chosen)
    do { try journal.save(to: journalPath) } catch { fail("the changes were made but the undo journal could not be written: \(error)") }
    let moved = journal.steps.filter { $0.kind == .move }.count
    let trashed = journal.steps.filter { $0.kind == .trash }.count
    print("Moved \(moved), sent \(trashed) to the trash. Undo with: omf undo")
    for item in skipped { print("skipped \(item.item): \(item.why)") }

case "undo":
    guard FileManager.default.fileExists(atPath: journalPath) else { fail("nothing to undo") }
    let journal: Journal
    do { journal = try Journal.load(from: journalPath) } catch { fail("cannot read \(journalPath): \(error)") }
    let skipped = Executor().undo(journal)
    try? FileManager.default.removeItem(atPath: journalPath)
    let restored = journal.steps.filter { $0.kind != .createFolder }.count - skipped.count
    print("Put back \(restored) item(s).")
    for item in skipped { print("not put back \(item.item): \(item.why)") }

case "duplicates":
    let (settings, _) = ready()
    let roots = displayRoots(settings)
    let groups = DuplicateFinder().find(inboxes: settings.inboxes, anchors: settings.anchors)
    if groups.isEmpty { print("No duplicates among the loose items.") }
    for group in groups {
        print("keep   \(Paths.display(group.keep, relativeTo: roots))")
        for path in group.remove { print("  copy \(Paths.display(path, relativeTo: roots))") }
    }

case "inside":
    guard arguments.positional.count == 1 else { fail("usage: omf inside FOLDER [--yes]") }
    let folder = Paths.normalize(arguments.positional[0])
    let memory = loadMemory()
    let snapshot = FolderScanner().scan(inboxes: [], anchors: [folder])
    let plan = InsideTidier(memory: memory).plan(folder: folder, snapshot: snapshot)
    if plan.proposals.isEmpty {
        print("Nothing to tidy inside \(Paths.name(folder)).")
        break
    }
    if !arguments.yes {
        print(PlanText.render(plan, roots: [folder]))
        print("\nNothing was changed. Run again with --yes to do this.")
        break
    }
    let (journal, skipped) = Executor().apply(plan.actionable(minimum: .medium))
    do { try journal.save(to: journalPath) } catch { fail("the changes were made but the undo journal could not be written: \(error)") }
    print("Moved \(journal.steps.filter { $0.kind == .move }.count) file(s). Undo with: omf undo")
    for item in skipped { print("skipped \(item.item): \(item.why)") }

case "learn":
    guard arguments.positional.count == 2 else { fail("usage: omf learn ITEM FOLDER") }
    let (settings, loaded) = ready()
    var memory = loaded
    let item = Paths.normalize(arguments.positional[0])
    let folder = Paths.normalize(arguments.positional[1])
    let snapshot = FolderScanner().scan(inboxes: settings.inboxes, anchors: settings.anchors)
    let sorter = Sorter(snapshot: snapshot, config: Sorter.Config(inboxes: settings.inboxes, anchors: settings.anchors), memory: memory)
    let features = sorter.features(of: item)
    if features.isEmpty { fail("\(item) is not one of the loose items, or its name has no words to learn from") }
    let previous = sorter.decide(item).destination
    memory.learn(features: features, chosen: folder, rejected: previous == folder ? nil : previous)
    saveMemory(memory)
    print("Remembered: \(Paths.name(item)) belongs in \(Paths.display(folder, relativeTo: displayRoots(settings))).")

case "habit":
    guard arguments.positional.count == 2, let kind = ItemKind(rawValue: arguments.positional[0]) else {
        fail("usage: omf habit screenshot|screenRecording|installer trash|leave|move:FOLDER")
    }
    let action: Habit.Action
    switch arguments.positional[1] {
    case "trash": action = .trash
    case "leave": action = .leave
    case let text where text.hasPrefix("move:"): action = .move(to: Paths.normalize(String(text.dropFirst(5))))
    default: fail("the action is trash, leave or move:FOLDER")
    }
    var memory = loadMemory()
    memory.setHabit(Habit(kind: kind, action: action))
    saveMemory(memory)
    print("Habit saved for \(kind.rawValue).")

default:
    fail("unknown command \(arguments.command). Try: omf help")
}
