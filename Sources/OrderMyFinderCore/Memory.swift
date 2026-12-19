import Foundation

/// What a person decided for one kind of item, in words they can read and change.
public struct Habit: Codable, Equatable {
    public enum Action: Codable, Equatable {
        case trash
        case move(to: String)
        case leave
    }

    public var kind: ItemKind
    public var action: Action
    /// When false (the default) the habit still goes through the plan and needs a confirmation.
    public var automatic: Bool

    public init(kind: ItemKind, action: Action, automatic: Bool = false) {
        self.kind = kind
        self.action = action
        self.automatic = automatic
    }
}

/// Everything the app has learned from one person. Stored as a JSON file on their Mac.
public struct Memory: Codable, Equatable {
    /// "An item like this belongs in that folder", recorded when a proposal is corrected or confirmed by hand.
    public struct Correction: Codable, Equatable {
        public var features: [String: Double]
        public var chosen: String
        public var rejected: String?
        public var date: Date

        public init(features: [String: Double], chosen: String, rejected: String? = nil, date: Date = Date()) {
            self.features = features
            self.chosen = chosen
            self.rejected = rejected
            self.date = date
        }
    }

    public var habits: [Habit]
    public var corrections: [Correction]
    /// Words that appear everywhere and say nothing, typically the person's own name.
    public var ignoredWords: [String]

    public init(habits: [Habit] = [], corrections: [Correction] = [], ignoredWords: [String] = []) {
        self.habits = habits
        self.corrections = corrections
        self.ignoredWords = ignoredWords
    }

    public func habit(for kind: ItemKind) -> Habit? {
        habits.first { $0.kind == kind }
    }

    public mutating func setHabit(_ habit: Habit) {
        habits.removeAll { $0.kind == habit.kind }
        habits.append(habit)
    }

    public mutating func learn(features: [String: Double], chosen: String, rejected: String? = nil) {
        corrections.append(Correction(features: features, chosen: chosen, rejected: rejected))
    }

    public static func load(from path: String) throws -> Memory {
        guard FileManager.default.fileExists(atPath: path) else { return Memory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Memory.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    }

    public func save(to path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(atPath: Paths.parent(path), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
