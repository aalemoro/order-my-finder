import XCTest
@testable import OrderMyFinderCore

final class InsideTests: XCTestCase {
    private var root = ""
    private var folder = ""

    /// A folder that grew without order: three invoices, three cover letters, two
    /// insurance papers of which one is already filed, and two files with nothing in common.
    override func setUpWithError() throws {
        root = Paths.normalize(NSTemporaryDirectory() + "/omf-inside-" + UUID().uuidString)
        folder = Paths.join(root, "Admin")
        let files = [
            "Admin/invoice_2024_01.pdf", "Admin/invoice_2024_02.pdf", "Admin/Invoice March.pdf",
            "Admin/Cover Letter - Goldman.pdf", "Admin/Cover_Letter_KPMG.pdf", "Admin/cover letter hsbc.docx",
            "Admin/car insurance renewal 2026.pdf",
            "Admin/Insurance/car insurance policy.pdf", "Admin/Insurance/insurance claim form.pdf",
            "Admin/Taxes/tax return 2024.pdf", "Admin/Taxes/tax receipt.pdf",
            "Admin/random notes.txt", "Admin/boarding pass.pdf",
        ]
        for (index, file) in files.enumerated() {
            let path = Paths.join(root, file)
            try FileManager.default.createDirectory(atPath: Paths.parent(path), withIntermediateDirectories: true)
            try Data("\(index)".utf8).write(to: URL(fileURLWithPath: path))
        }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: root)
    }

    private func plan() -> Plan {
        InsideTidier().plan(folder: folder, snapshot: FolderScanner().scan(inboxes: [], anchors: [folder]))
    }

    private func destination(_ plan: Plan, _ name: String) -> String? {
        if case .move(let directory)? = plan.proposal(for: Paths.join(folder, name))?.action { return directory }
        return nil
    }

    func testAFileJoinsTheSubfolderThatAlreadyHoldsItsKind() {
        let plan = plan()
        XCTAssertEqual(destination(plan, "car insurance renewal 2026.pdf"), Paths.join(folder, "Insurance"))
        XCTAssertEqual(plan.proposal(for: Paths.join(folder, "car insurance renewal 2026.pdf"))?.confidence, .high)
    }

    func testFilesThatShareAWordAreGatheredUnderItsName() {
        let plan = plan()
        for name in ["invoice_2024_01.pdf", "invoice_2024_02.pdf", "Invoice March.pdf"] {
            XCTAssertEqual(destination(plan, name), Paths.join(folder, "Invoice"), name)
            XCTAssertEqual(plan.proposal(for: Paths.join(folder, name))?.reason, .grouped(name: "Invoice", count: 3), name)
            XCTAssertEqual(plan.proposal(for: Paths.join(folder, name))?.confidence, .medium, name)
        }
    }

    func testAGroupIsNamedByEveryWordItsFilesShare() {
        let plan = plan()
        for name in ["Cover Letter - Goldman.pdf", "Cover_Letter_KPMG.pdf", "cover letter hsbc.docx"] {
            XCTAssertEqual(destination(plan, name), Paths.join(folder, "Cover Letter"), name)
        }
    }

    func testWhatHasNoCompanyIsLeftAlone() {
        let plan = plan()
        XCTAssertNil(plan.proposal(for: Paths.join(folder, "random notes.txt")))
        XCTAssertNil(plan.proposal(for: Paths.join(folder, "boarding pass.pdf")))
        XCTAssertEqual(plan.proposals.count, 7)
    }

    func testSubfoldersAndTheirContentsAreNeverTouched() {
        for proposal in plan().proposals {
            XCTAssertEqual(Paths.parent(proposal.item), folder)
            XCTAssertFalse(proposal.isDirectory)
        }
    }

    func testTwoFilesAreNotEnoughForANewFolder() throws {
        try FileManager.default.removeItem(atPath: Paths.join(folder, "Invoice March.pdf"))
        let plan = plan()
        XCTAssertNil(plan.proposal(for: Paths.join(folder, "invoice_2024_01.pdf")))
    }

    func testAWordEveryFileHasDoesNotSplitThem() throws {
        let scans = Paths.join(root, "Scans")
        try FileManager.default.createDirectory(atPath: scans, withIntermediateDirectories: true)
        for name in ["scan a.pdf", "scan b.pdf", "scan c.pdf", "scan d.pdf"] {
            try Data(name.utf8).write(to: URL(fileURLWithPath: Paths.join(scans, name)))
        }
        let plan = InsideTidier().plan(folder: scans, snapshot: FolderScanner().scan(inboxes: [], anchors: [scans]))
        XCTAssertEqual(plan.proposals, [])
    }

    func testApplyingCreatesTheFoldersAndUndoRemovesThem() {
        let executor = Executor(trash: FolderTrash(directory: Paths.join(root, "Trash")))
        let (journal, skipped) = executor.apply(plan().actionable(minimum: .medium))
        XCTAssertEqual(skipped, [])
        let manager = FileManager.default
        XCTAssertTrue(manager.fileExists(atPath: Paths.join(folder, "Invoice/Invoice March.pdf")))
        XCTAssertTrue(manager.fileExists(atPath: Paths.join(folder, "Cover Letter/Cover_Letter_KPMG.pdf")))
        XCTAssertTrue(manager.fileExists(atPath: Paths.join(folder, "Insurance/car insurance renewal 2026.pdf")))
        XCTAssertTrue(manager.fileExists(atPath: Paths.join(folder, "random notes.txt")))

        XCTAssertEqual(executor.undo(journal), [])
        XCTAssertTrue(manager.fileExists(atPath: Paths.join(folder, "Invoice March.pdf")))
        XCTAssertFalse(manager.fileExists(atPath: Paths.join(folder, "Invoice")))
        XCTAssertFalse(manager.fileExists(atPath: Paths.join(folder, "Cover Letter")))
    }

    // MARK: - Related words

    private struct FakeNeighbors: WordNeighbors {
        func neighbors(of word: String) -> [(word: String, strength: Double)] {
            word == "calculus" ? [(word: "algebra", strength: 0.8)] : []
        }
    }

    /// No folder contains the word "calculus". With related words, the folder that holds
    /// algebra notes becomes a suggestion; the file is still not moved on that alone.
    func testARelatedWordSuggestsAFolderWithoutMovingAnything() {
        let nodes = [
            Node(path: "/d", isDirectory: true),
            Node(path: "/d/Mathematics", isDirectory: true),
            Node(path: "/d/Mathematics/algebra notes.pdf", isDirectory: false),
            Node(path: "/d/Recipes", isDirectory: true),
            Node(path: "/d/Recipes/lasagne.pdf", isDirectory: false),
            Node(path: "/d/calculus sheet.docx", isDirectory: false),
        ]
        let snapshot = Snapshot(nodes: nodes)
        let config = Sorter.Config(inboxes: ["/d"], anchors: ["/d/Mathematics", "/d/Recipes"])

        let plain = Sorter(snapshot: snapshot, config: config).rank("/d/calculus sheet.docx")
        XCTAssertEqual(plain.first?.sharedWords, [])

        let related = Sorter(snapshot: snapshot, config: config, neighbors: FakeNeighbors())
        let best = related.rank("/d/calculus sheet.docx").first
        XCTAssertEqual(best?.folder, "/d/Mathematics")
        XCTAssertEqual(best?.sharedWords, ["calculus ~ algebra"])
        XCTAssertGreaterThan(best?.score ?? 0, 0)
        XCTAssertLessThan(best?.score ?? 1, Sorter.highScore)
    }
}
