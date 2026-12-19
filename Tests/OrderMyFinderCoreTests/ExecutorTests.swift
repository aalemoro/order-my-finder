import XCTest
@testable import OrderMyFinderCore

final class ExecutorTests: XCTestCase {
    private var desktop: MessyDesktop!
    private var executor: Executor!

    override func setUpWithError() throws {
        desktop = try MessyDesktop()
        executor = Executor(trash: FolderTrash(directory: desktop.path("Trash")))
    }

    override func tearDown() {
        desktop.remove()
    }

    func testApplyingThePlanFilesThingsAndLosesNothing() {
        let before = desktop.listing()
        let (journal, skipped) = executor.apply(desktop.plan().actionable(minimum: .medium))
        XCTAssertEqual(skipped, [])
        XCTAssertFalse(journal.steps.isEmpty)

        XCTAssertTrue(desktop.exists("Desktop/Research Assistant/COI/COI_extraction_results_6.xlsx"))
        XCTAssertTrue(desktop.exists("Desktop/CVs/Rossi_CV.pdf"))
        XCTAssertTrue(desktop.exists("Desktop/Bocconi/Macroeconomics/macro/ps3 solutions.pdf"))
        XCTAssertTrue(desktop.exists("Desktop/LSE/.Rhistory"))
        XCTAssertTrue(desktop.exists("Desktop/LSE/.RData"))
        XCTAssertTrue(desktop.exists("Desktop/ISOs/ubuntu-25.10-desktop-amd64.iso"))
        XCTAssertFalse(desktop.exists("Desktop/COI_extraction_results_6.xlsx"))

        // What the plan was unsure about has not moved.
        XCTAssertTrue(desktop.exists("Desktop/AOS.pdf"))
        XCTAssertTrue(desktop.exists("Desktop/AOS 2.pdf"))
        XCTAssertTrue(desktop.exists("Desktop/LSE/lse_analysis.R"))

        // Duplicates are in the trash folder, not gone.
        XCTAssertTrue(desktop.exists("Trash/Rossi_1234567_submission (1).zip"))
        XCTAssertTrue(desktop.exists("Trash/Mario_Rossi_1234567 2/report.pdf"))

        // Same number of files as before: nothing deleted, nothing overwritten.
        XCTAssertEqual(desktop.listing().count, before.count)
    }

    func testUndoPutsEverythingBackExactly() {
        let before = desktop.listing()
        let (journal, _) = executor.apply(desktop.plan().actionable(minimum: .medium))
        XCTAssertNotEqual(desktop.listing(), before)

        XCTAssertEqual(executor.undo(journal), [])
        XCTAssertEqual(desktop.listing(), before)
    }

    func testTheJournalSurvivesBeingSavedAndLoaded() throws {
        let before = desktop.listing()
        let (journal, _) = executor.apply(desktop.plan().actionable(minimum: .high))
        let file = desktop.path("state/last-run.json")
        try journal.save(to: file)

        let loaded = try Journal.load(from: file)
        XCTAssertEqual(loaded.steps, journal.steps)
        XCTAssertEqual(executor.undo(loaded), [])
        XCTAssertEqual(desktop.listing().filter { !$0.hasPrefix("state/") }, before)
    }

    /// A file with the same name is already in the destination, and it is a different file.
    func testAnExistingFileIsNeverOverwritten() throws {
        let existing = desktop.path("Desktop/CVs/ROSSI_MARIO_CV.pdf")
        try Data("an older CV".utf8).write(to: URL(fileURLWithPath: existing))

        _ = executor.apply(desktop.plan().actionable(minimum: .high))

        XCTAssertEqual(try String(contentsOfFile: existing, encoding: .utf8), "an older CV")
        XCTAssertEqual(
            try String(contentsOfFile: desktop.path("Desktop/CVs/ROSSI_MARIO_CV 2.pdf"), encoding: .utf8), "CV-BYTES-2")
    }

    /// Once LSE is known to belong under Research Assistant, the R session files reach
    /// it first and then travel with it.
    func testFilesHeadedForALooseFolderArriveBeforeItMoves() {
        let item = desktop.path("Desktop/LSE")
        var memory = MessyDesktop.owner
        let sorter = Sorter(snapshot: desktop.snapshot(), config: desktop.config, memory: memory)
        memory.learn(features: sorter.features(of: item), chosen: desktop.path("Desktop/Research Assistant"))

        let before = desktop.listing()
        let (journal, skipped) = executor.apply(desktop.plan(memory: memory).actionable(minimum: .medium))
        XCTAssertEqual(skipped, [])
        XCTAssertTrue(desktop.exists("Desktop/Research Assistant/LSE/.Rhistory"))
        XCTAssertTrue(desktop.exists("Desktop/Research Assistant/LSE/.RData"))
        XCTAssertTrue(desktop.exists("Desktop/Research Assistant/LSE/lse_analysis.R"))
        XCTAssertFalse(desktop.exists("Desktop/LSE"))

        XCTAssertEqual(executor.undo(journal), [])
        XCTAssertEqual(desktop.listing(), before)
    }

    func testAnItemThatDisappearedIsSkippedNotInvented() throws {
        let proposals = desktop.plan().actionable(minimum: .high)
        let gone = desktop.path("Desktop/Exam.pdf")
        try FileManager.default.removeItem(atPath: gone)

        let (_, skipped) = executor.apply(proposals)
        XCTAssertEqual(skipped, [Skipped(item: gone, why: "no longer there")])
    }

    func testUndoDoesNotClobberAFileThatTookTheOldName() throws {
        let (journal, _) = executor.apply(desktop.plan().actionable(minimum: .high))
        let old = desktop.path("Desktop/Exam.pdf")
        try Data("a new exam".utf8).write(to: URL(fileURLWithPath: old))

        let skipped = executor.undo(journal)
        XCTAssertEqual(skipped, [Skipped(item: old, why: "something else now has its old name")])
        XCTAssertEqual(try String(contentsOfFile: old, encoding: .utf8), "a new exam")
        XCTAssertTrue(desktop.exists("Desktop/Bocconi/Exams/Exam.pdf"))
    }

    func testFreeNames() throws {
        let directory = desktop.path("Desktop/CVs")
        let manager = FileManager.default
        XCTAssertEqual(
            Executor.freeName(in: directory, for: "new.pdf", isDirectory: false, fileManager: manager),
            Paths.join(directory, "new.pdf"))
        XCTAssertEqual(
            Executor.freeName(in: directory, for: "CV research.pdf", isDirectory: false, fileManager: manager),
            Paths.join(directory, "CV research 2.pdf"))
        try Data().write(to: URL(fileURLWithPath: Paths.join(directory, "CV research 2.pdf")))
        XCTAssertEqual(
            Executor.freeName(in: directory, for: "CV research.pdf", isDirectory: false, fileManager: manager),
            Paths.join(directory, "CV research 3.pdf"))
        XCTAssertEqual(
            Executor.freeName(in: desktop.path("Desktop"), for: "CVs", isDirectory: true, fileManager: manager),
            desktop.path("Desktop/CVs 2"))
    }
}
