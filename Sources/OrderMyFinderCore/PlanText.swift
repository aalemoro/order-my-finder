import Foundation

/// A plan as plain text, for the command line and for reading test output.
public enum PlanText {
    public static func render(_ plan: Plan, roots: [String]) -> String {
        func show(_ path: String) -> String { Paths.display(path, relativeTo: roots) }
        var lines: [String] = []
        var askCounts: [ItemKind: Int] = [:]
        var moves = 0, trashed = 0, undecided = 0, left = 0

        for proposal in plan.proposals {
            switch proposal.action {
            case .move(let destination):
                moves += 1
                lines.append("MOVE  \(dots(proposal.confidence))  \(show(proposal.item))  ->  \(show(destination))    \(describe(proposal.reason, show: show))")
            case .trash:
                trashed += 1
                lines.append("TRASH \(dots(proposal.confidence))  \(show(proposal.item))    \(describe(proposal.reason, show: show))")
            case .keep:
                if case .needsHabit(let kind) = proposal.reason {
                    askCounts[kind, default: 0] += 1
                } else if proposal.reason == .uncertain || isArchiveNote(proposal.reason) {
                    undecided += 1
                    var line = "KEEP       \(show(proposal.item))    \(describe(proposal.reason, show: show))"
                    if !proposal.alternatives.isEmpty {
                        line += " (maybe \(proposal.alternatives.map(show).joined(separator: ", ")))"
                    }
                    lines.append(line)
                } else {
                    left += 1
                    lines.append("KEEP       \(show(proposal.item))    \(describe(proposal.reason, show: show))")
                }
            }
        }
        for kind in ItemKind.allCases {
            guard let count = askCounts[kind] else { continue }
            undecided += count
            lines.append("ASK        \(count) x \(kind.rawValue): no habit yet (omf habit \(kind.rawValue) trash|leave|move:FOLDER)")
        }
        lines.append("")
        lines.append("\(moves) to move, \(trashed) to trash, \(undecided) to decide, \(left) left alone")
        return lines.joined(separator: "\n")
    }

    static func dots(_ confidence: Confidence) -> String {
        switch confidence {
        case .high: return "***"
        case .medium: return "**."
        case .low: return "*.."
        }
    }

    private static func isArchiveNote(_ reason: Reason) -> Bool {
        if case .archiveOfFolder = reason { return true }
        return false
    }

    public static func describe(_ reason: Reason, show: (String) -> String) -> String {
        switch reason {
        case .matches(let words, let similarTo):
            var parts: [String] = []
            if !words.isEmpty { parts.append("shares " + words.map { "\"\($0)\"" }.joined(separator: ", ")) }
            if let similarTo { parts.append("like \(Paths.name(similarTo))") }
            return parts.isEmpty ? "resembles what is there" : parts.joined(separator: "; ")
        case .remembered:
            return "you decided this before"
        case .habit(let kind):
            return "your habit for \(kind.rawValue)"
        case .companion(let leader):
            return "goes with \(Paths.name(leader))"
        case .archiveOfFolder(let folder):
            return "archive of the folder \(Paths.name(folder))"
        case .duplicate(let kept):
            return "identical to \(show(kept))"
        case .temporaryFile:
            return "left behind by a program"
        case .needsHabit(let kind):
            return "no habit yet for \(kind.rawValue)"
        case .inProgress:
            return "still downloading"
        case .uncertain:
            return "not sure where this belongs"
        case .grouped(let name, let count):
            return "one of \(count) files about \"\(name)\""
        }
    }
}
