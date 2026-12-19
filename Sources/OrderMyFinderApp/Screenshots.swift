import AppKit
import OrderMyFinderCore
import SwiftUI

/// Draws the app's real screens to PNG files, over the synthetic desktop the tests use.
/// This is how the pictures in the README are made: `OrderMyFinderApp --screenshots FIXTURE OUTPUT`.
@MainActor
enum Screenshots {
    private struct Fixture: Decodable {
        struct Entry: Decodable {
            let path: String
            let content: String?
        }

        let anchors: [String]
        let inboxes: [String]
        let entries: [Entry]
    }

    private static let admin = [
        "invoice_2024_01.pdf", "invoice_2024_02.pdf", "Invoice March.pdf",
        "Cover Letter - Goldman.pdf", "Cover_Letter_KPMG.pdf", "cover letter hsbc.docx",
        "car insurance renewal 2026.pdf",
        "Insurance/car insurance policy.pdf", "Insurance/insurance claim form.pdf",
        "Taxes/tax return 2024.pdf", "Taxes/tax receipt.pdf",
        "random notes.txt", "boarding pass.pdf",
    ]

    static func run(fixture: String, output: String) {
        do {
            try make(fixture: fixture, output: output)
        } catch {
            FileHandle.standardError.write(Data("screenshots failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func make(fixture: String, output: String) throws {
        let manager = FileManager.default
        let root = Paths.normalize(NSTemporaryDirectory() + "/omf-screens-" + UUID().uuidString)
        defer { try? manager.removeItem(atPath: root) }

        let decoded = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: fixture)))
        var files = decoded.entries.filter { !$0.path.hasSuffix("/") }.map { (path: $0.path, content: $0.content ?? "") }
        for (index, name) in admin.enumerated() {
            files.append((path: "Documents/Admin/" + name, content: "admin \(index)"))
        }
        for file in files {
            let path = Paths.join(root, file.path)
            try manager.createDirectory(atPath: Paths.parent(path), withIntermediateDirectories: true)
            try Data(file.content.utf8).write(to: URL(fileURLWithPath: path))
        }

        let model = AppModel(stateDirectory: Paths.join(root, ".state"))
        model.settings.inboxes = decoded.inboxes.map { Paths.join(root, $0) }
        model.settings.anchors = decoded.anchors.map { Paths.join(root, $0) }
        model.memory = Memory(ignoredWords: ["Mario Rossi"])
        model.showsSetup = false
        model.lookNow()

        try manager.createDirectory(atPath: output, withIntermediateDirectories: true)
        model.section = .plan
        try save(model, to: Paths.join(output, "plan.png"), dark: false)
        try save(model, to: Paths.join(output, "plan-dark.png"), dark: true)
        model.section = .decide
        try save(model, to: Paths.join(output, "decide.png"), dark: false)
        model.section = .duplicates
        try save(model, to: Paths.join(output, "duplicates.png"), dark: false)
        model.lookInside(Paths.join(root, "Documents/Admin"))
        model.section = .inside
        try save(model, to: Paths.join(output, "inside.png"), dark: false)
        print("moves \(model.moves.count), trash \(model.trash.count), to decide \(model.count(for: .decide)), inside \(model.insidePlan.proposals.count)")
        print("related words available: \(SystemWordNeighbors.shared.isAvailable)")
    }

    private struct RenderingFailed: Error {}

    private static func save(_ model: AppModel, to path: String, dark: Bool) throws {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let view = RootView()
            .environmentObject(model)
            .environment(\.isStill, true)
            .environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: 1120, height: 720)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw RenderingFailed() }
        try png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
    }
}
