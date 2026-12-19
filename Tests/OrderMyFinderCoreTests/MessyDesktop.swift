import Foundation
import XCTest
@testable import OrderMyFinderCore

/// A real folder tree on disk, built from Fixtures/messy-desktop.json: a desktop with a
/// few main folders (Bocconi, Jobs, CVs, …) and some fifty loose files and folders.
/// It is synthetic: the names are made up to reproduce the kinds of mess the app must sort.
final class MessyDesktop {
    private struct Fixture: Decodable {
        struct Entry: Decodable {
            let path: String
            let content: String?
        }

        let anchors: [String]
        let inboxes: [String]
        let entries: [Entry]
    }

    let root: String
    let inboxes: [String]
    let anchors: [String]

    init() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "messy-desktop", withExtension: "json", subdirectory: "Fixtures"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let root = Paths.normalize(NSTemporaryDirectory() + "/omf-" + UUID().uuidString)
        self.root = root
        let manager = FileManager.default
        for entry in fixture.entries {
            let path = Paths.join(root, entry.path)
            if entry.path.hasSuffix("/") {
                try manager.createDirectory(atPath: String(path.dropLast()), withIntermediateDirectories: true)
            } else {
                try manager.createDirectory(atPath: Paths.parent(path), withIntermediateDirectories: true)
                try Data((entry.content ?? "").utf8).write(to: URL(fileURLWithPath: path))
            }
        }
        inboxes = fixture.inboxes.map { Paths.join(root, $0) }
        anchors = fixture.anchors.map { Paths.join(root, $0) }
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: root)
    }

    func path(_ relative: String) -> String { Paths.join(root, relative) }

    func exists(_ relative: String) -> Bool {
        FileManager.default.fileExists(atPath: path(relative))
    }

    /// Every file under the root, relative and sorted. Empty folders are not listed.
    func listing() -> [String] {
        var out: [String] = []
        func walk(_ directory: String) {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [] {
                let path = Paths.join(directory, name)
                var isDirectory: ObjCBool = false
                _ = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                if isDirectory.boolValue { walk(path) } else { out.append(String(path.dropFirst(root.count + 1))) }
            }
        }
        walk(root)
        return out.sorted()
    }

    var config: Sorter.Config { Sorter.Config(inboxes: inboxes, anchors: anchors) }

    /// The owner of this desktop is called Mario Rossi; his name is on half the files.
    static let owner = Memory(ignoredWords: ["Mario Rossi"])

    func snapshot() -> Snapshot {
        FolderScanner().scan(inboxes: inboxes, anchors: anchors)
    }

    func duplicates() -> [DuplicateGroup] {
        DuplicateFinder().find(inboxes: inboxes, anchors: anchors)
    }

    func plan(memory: Memory = MessyDesktop.owner) -> Plan {
        Planner(config: config, memory: memory).plan(snapshot: snapshot(), duplicates: duplicates())
    }
}
