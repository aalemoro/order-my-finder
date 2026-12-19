import AppKit
import OrderMyFinderCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(Theme.line).frame(width: 1)
            VStack(spacing: 0) {
                switch model.section {
                case .plan: PlanScreen()
                case .decide: DecideScreen()
                case .duplicates: DuplicatesScreen()
                case .inside: InsideScreen()
                case .habits: HabitsScreen()
                case .history: HistoryScreen()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.paper)
        }
        .frame(minWidth: 940, minHeight: 620)
        .background(Theme.side)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear.frame(height: 34)
            ForEach(AppModel.Section.allCases) { section in
                SidebarItem(section: section)
            }
            Spacer()
            places
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
        .frame(width: 214)
    }

    private var places: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Tidying")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
            ForEach(model.settings.inboxes, id: \.self) { inbox in
                Text(Paths.name(inbox))
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            Button("Change places and folders") { model.showsSetup = true }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .padding(.top, 4)
        }
        .padding(.horizontal, 8)
    }
}

struct SidebarItem: View {
    @EnvironmentObject var model: AppModel
    let section: AppModel.Section

    private var isSelected: Bool { model.section == section }

    var body: some View {
        Button {
            model.section = section
        } label: {
            HStack(spacing: 9) {
                Pixel(color: isSelected ? Theme.accent : Theme.line)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                Spacer()
                if model.count(for: section) > 0 {
                    Text("\(model.count(for: section))")
                        .font(Font.system(size: 12).monospacedDigit())
                        .foregroundColor(Theme.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Plan

struct PlanScreen: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScreenHeader(title: "Plan", summary: model.planSummary) {
            Button("Look again") { model.look() }
                .buttonStyle(QuietButtonStyle())
                .disabled(model.isWorking)
            Button(model.tidyTitle) { model.tidy() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.selected.isEmpty || model.isWorking)
        }
        Rule()
        if let notice = model.notice { NoticeBar(text: notice) }
        if model.moves.isEmpty && model.trash.isEmpty {
            if model.isWorking || !model.hasLooked {
                EmptyMessage(title: "Reading your folders", detail: "The first look takes longest: every file already in place is an example to learn from.")
            } else {
                EmptyMessage(title: "Nothing is out of place", detail: "Loose files will show up here with the folder they belong in. Anything the model is unsure about waits in To decide.")
            }
        } else {
            Scrolling {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.groupedMoves) { group in
                        FolderHeading(folder: group.folder, count: group.items.count)
                        ForEach(group.items, id: \.item) { proposal in
                            ProposalRow(proposal: proposal)
                        }
                    }
                    if !model.trash.isEmpty {
                        TrashHeading(count: model.trash.count)
                        ForEach(model.trash, id: \.item) { proposal in
                            ProposalRow(proposal: proposal, offersOtherPlaces: false)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
    }
}

struct TrashHeading: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "trash")
                .font(.system(size: 13))
                .foregroundColor(Theme.muted)
                .frame(width: 20, height: 20)
            Text("Trash")
                .font(.system(size: 13, weight: .semibold))
            Text("you can put these back from the Trash")
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
            Spacer()
            Text("\(count)")
                .font(Font.system(size: 12).monospacedDigit())
                .foregroundColor(Theme.muted)
        }
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}

// MARK: - To decide

struct DecideScreen: View {
    @EnvironmentObject var model: AppModel

    private var summary: String {
        let waiting = model.count(for: .decide)
        if waiting == 0 { return "Nothing is waiting for you." }
        return "The model will not guess these. Each answer is remembered, so it asks less every time."
    }

    var body: some View {
        ScreenHeader(title: "To decide", summary: summary) { EmptyView() }
        Rule()
        if model.undecided.isEmpty && model.questions.isEmpty {
            EmptyMessage(title: "Nothing to decide", detail: "When a file could belong in two places, or nowhere you have yet, it waits here instead of being moved.")
        } else {
            Scrolling {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.questions) { question in
                        HabitQuestion(kind: question.kind, count: question.count)
                    }
                    if !model.undecided.isEmpty {
                        Text("Where do these belong?")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.top, 20)
                            .padding(.bottom, 6)
                        ForEach(model.undecided, id: \.item) { proposal in
                            UndecidedRow(proposal: proposal)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
    }
}

extension ItemKind {
    var plural: String {
        switch self {
        case .screenshot: return "screenshots"
        case .screenRecording: return "screen recordings"
        case .installer: return "installers"
        case .temporary: return "leftover files"
        case .partialDownload: return "unfinished downloads"
        case .service: return "session files"
        case .regular: return "files"
        }
    }
}

/// Asked once per kind of item. The answer becomes a habit.
struct HabitQuestion: View {
    @EnvironmentObject var model: AppModel
    let kind: ItemKind
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(count) \(kind.plural). What should happen to \(kind.plural), now and from here on?")
                .font(.system(size: 13, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Move to Trash") { model.setHabit(kind, .trash) }
                    .buttonStyle(QuietButtonStyle())
                Button("Leave them") { model.setHabit(kind, .leave) }
                    .buttonStyle(QuietButtonStyle())
                Button("Choose a folder…") {
                    if let folder = AppModel.pickFolder(message: "Where should \(kind.plural) go?") {
                        model.setHabit(kind, .move(to: folder))
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rule() }
    }
}

struct UndecidedRow: View {
    @EnvironmentObject var model: AppModel
    let proposal: Proposal

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(path: proposal.item)
            Text(Paths.name(proposal.item))
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if case .archiveOfFolder = proposal.reason {
                Text(model.explain(proposal.reason))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 16)
            ForEach(proposal.alternatives.prefix(2), id: \.self) { folder in
                Button(Paths.name(folder)) { model.choose(folder, for: proposal.item) }
                    .buttonStyle(QuietButtonStyle())
                    .help(model.show(folder))
            }
            Button("Choose…") { model.chooseFolder(for: proposal.item) }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(.vertical, 5)
    }
}

// MARK: - Duplicates

struct DuplicatesScreen: View {
    @EnvironmentObject var model: AppModel

    private var summary: String {
        let count = model.duplicates.count
        if count == 0 { return "No loose file or folder is a copy of another." }
        return "\(count) loose \(count == 1 ? "copy" : "copies") of something you already have. Compared byte for byte, never by name."
    }

    var body: some View {
        ScreenHeader(title: "Duplicates", summary: summary) {
            Button(model.selectedDuplicates.count == 1 ? "Move 1 copy to the Trash" : "Move \(model.selectedDuplicates.count) copies to the Trash") {
                model.tidyDuplicates()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.selectedDuplicates.isEmpty || model.isWorking)
        }
        Rule()
        if let notice = model.notice { NoticeBar(text: notice) }
        if model.duplicates.isEmpty {
            EmptyMessage(title: "No duplicates", detail: "Two files with similar names are not duplicates. Only identical content counts, and only loose copies are offered for the Trash.")
        } else {
            Scrolling {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.duplicates, id: \.item) { proposal in
                        ProposalRow(proposal: proposal, offersOtherPlaces: false, showsPath: true)
                    }
                }
                .padding(.trailing, 28)
                .padding(.vertical, 12)
            }
        }
    }
}

// MARK: - Inside a folder

struct InsideScreen: View {
    @EnvironmentObject var model: AppModel

    private var summary: String {
        guard let folder = model.insideFolder else {
            return "Pick a folder. Loose files go into the subfolders it has, and files that share a word get a subfolder of their own."
        }
        let count = model.insidePlan.proposals.count
        if count == 0 { return "\(model.show(folder)) is in order." }
        return "\(count) loose file\(count == 1 ? "" : "s") in \(model.show(folder)) can be filed."
    }

    private var tidyTitle: String {
        let count = model.selectedInside.count
        return count == 1 ? "Tidy 1 file" : "Tidy \(count) files"
    }

    var body: some View {
        ScreenHeader(title: "Inside a folder", summary: summary) {
            Button("Choose a folder…") {
                if let folder = AppModel.pickFolder(message: "Which folder should be tidied inside?") {
                    model.lookInside(folder)
                }
            }
            .buttonStyle(QuietButtonStyle())
            Button(tidyTitle) { model.tidyInside() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.selectedInside.isEmpty)
        }
        Rule()
        if let notice = model.notice { NoticeBar(text: notice) }
        Scrolling {
            VStack(alignment: .leading, spacing: 0) {
                FolderChips()
                ForEach(AppModel.group(model.insidePlan.proposals)) { group in
                    FolderHeading(folder: group.folder, count: group.items.count)
                    ForEach(group.items, id: \.item) { proposal in
                        ProposalRow(proposal: proposal, offersOtherPlaces: false)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }
}

/// The main folders, as a quick way to pick one.
struct FolderChips: View {
    @EnvironmentObject var model: AppModel

    @Environment(\.isStill) private var isStill

    private var chips: some View {
        HStack(spacing: 8) {
            ForEach(model.settings.anchors, id: \.self) { folder in
                Button(Paths.name(folder)) { model.lookInside(folder) }
                    .buttonStyle(QuietButtonStyle(selected: model.insideFolder == folder))
            }
            if let folder = model.insideFolder, !model.settings.anchors.contains(folder) {
                Button(Paths.name(folder)) { model.lookInside(folder) }
                    .buttonStyle(QuietButtonStyle(selected: true))
            }
        }
        .padding(.vertical, 1)
    }

    var body: some View {
        Group {
            if isStill {
                chips
            } else {
                ScrollView(.horizontal, showsIndicators: false) { chips }
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 4)
    }
}

// MARK: - Habits

struct HabitsScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var words = ""

    var body: some View {
        ScreenHeader(title: "Habits", summary: "What you decided once, in words you can change. A habit wins over the model.") { EmptyView() }
        Rule()
        Scrolling {
            VStack(alignment: .leading, spacing: 0) {
                ForEach([ItemKind.screenshot, .screenRecording, .installer], id: \.self) { kind in
                    HabitRow(kind: kind)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Words to ignore")
                        .font(.system(size: 13, weight: .medium))
                    Text("Words that are on everything and say nothing about where a file goes. Your own name is the usual one. Separate them with commas.")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        TextField("Your name", text: $words)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 320)
                        Button("Save") { model.setIgnoredWords(words) }
                            .buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rule() }

                Button {
                    model.setAutoTidy(!model.autoTidy)
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Checkmark(isOn: model.autoTidy)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Keep tidy while the app is open")
                                .font(.system(size: 13, weight: .medium))
                            Text("Every two minutes, files the moves the model is sure of. Only files untouched for ten minutes, and never anything to the Trash. Each run can be undone in History.")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 18)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { words = model.memory.ignoredWords.joined(separator: ", ") }
    }
}

struct HabitRow: View {
    @EnvironmentObject var model: AppModel
    let kind: ItemKind

    private var current: Habit.Action? { model.habit(for: kind)?.action }

    private var folderTitle: String {
        if case .move(let folder)? = current { return "Go to \(Paths.name(folder))" }
        return "Choose a folder…"
    }

    private var isFolder: Bool {
        if case .move? = current { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(kind.plural.prefix(1).uppercased() + kind.plural.dropFirst())
                .font(.system(size: 13, weight: .medium))
                .frame(width: 150, alignment: .leading)
            Button("Ask me") { model.clearHabit(kind) }
                .buttonStyle(QuietButtonStyle(selected: current == nil))
            Button("Move to Trash") { model.setHabit(kind, .trash) }
                .buttonStyle(QuietButtonStyle(selected: current == .trash))
            Button("Leave them") { model.setHabit(kind, .leave) }
                .buttonStyle(QuietButtonStyle(selected: current == .leave))
            Button(folderTitle) {
                if let folder = AppModel.pickFolder(message: "Where should \(kind.plural) go?") {
                    model.setHabit(kind, .move(to: folder))
                }
            }
            .buttonStyle(QuietButtonStyle(selected: isFolder))
            Spacer()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rule() }
    }
}

// MARK: - History

struct HistoryScreen: View {
    @EnvironmentObject var model: AppModel

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private func summary(_ journal: Journal) -> String {
        let moved = journal.steps.filter { $0.kind == .move }.count
        let trashed = journal.steps.filter { $0.kind == .trash }.count
        var parts: [String] = []
        if moved > 0 { parts.append("moved \(moved)") }
        if trashed > 0 { parts.append("sent \(trashed) to the Trash") }
        let what = parts.isEmpty ? "changed nothing" : parts.joined(separator: " and ")
        return "The last run, \(HistoryScreen.dateFormatter.string(from: journal.date)), \(what)."
    }

    var body: some View {
        if let journal = model.lastRun {
            ScreenHeader(title: "History", summary: summary(journal)) {
                Button("Undo the last run") { model.undo() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Rule()
            if let notice = model.notice { NoticeBar(text: notice) }
            Scrolling {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(journal.steps.enumerated()), id: \.offset) { _, step in
                        if step.kind != .createFolder {
                            HStack(spacing: 10) {
                                Text(Paths.name(step.from))
                                    .font(.system(size: 13))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .layoutPriority(1)
                                Spacer(minLength: 16)
                                Text(step.kind == .trash ? "Trash" : model.show(Paths.parent(step.to ?? step.from)))
                                    .font(.system(size: 12))
                                    .foregroundColor(Theme.muted)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
        } else {
            ScreenHeader(title: "History", summary: "Nothing to undo.") { EmptyView() }
            Rule()
            if let notice = model.notice { NoticeBar(text: notice) }
            EmptyMessage(title: "No run yet", detail: "After you tidy, the last run is listed here and one button puts every file back where it was.")
        }
    }
}
