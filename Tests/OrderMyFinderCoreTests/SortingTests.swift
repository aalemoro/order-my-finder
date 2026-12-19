import XCTest
@testable import OrderMyFinderCore

final class SortingTests: XCTestCase {
    private var desktop: MessyDesktop!

    override func setUpWithError() throws {
        desktop = try MessyDesktop()
    }

    override func tearDown() {
        desktop.remove()
    }

    private func destination(_ proposal: Proposal?) -> String? {
        if case .move(let directory)? = proposal?.action { return directory }
        return nil
    }

    /// Printed so the whole plan can be read in the test log.
    func testPrintsThePlan() {
        print(PlanText.render(desktop.plan(), roots: [desktop.root]))
    }

    func testFilesGoWhereSimilarFilesAlreadyLive() {
        let plan = desktop.plan()
        let expected: [(item: String, folder: String, atLeast: Confidence)] = [
            ("Desktop/COI_extraction_results_6.xlsx", "Desktop/Research Assistant/COI", .high),
            ("Desktop/COI_results_7.html", "Desktop/Research Assistant/COI", .high),
            ("Desktop/COI_scores_reviewed.xlsx", "Desktop/Research Assistant/COI", .high),
            ("Desktop/Earnings_announcements.xlsx", "Desktop/Research Assistant/Earnings announcements", .high),
            ("Desktop/Earnings_announcement_list_v1.xlsx", "Desktop/Research Assistant/Earnings announcements", .high),
            ("Desktop/Rossi_CV.pdf", "Desktop/CVs", .high),
            ("Desktop/ROSSI_MARIO_CV.pdf", "Desktop/CVs", .high),
            ("Desktop/Mario Rossi Cover Letter Capital.pdf", "Desktop/Jobs", .medium),
            ("Desktop/Rossi_Cover_Letter_HSBC_Investment.pdf", "Desktop/Jobs", .medium),
            ("Desktop/Advanced_Mathematics_course_EN.txt", "Desktop/Bocconi/Mathematics", .high),
            ("Desktop/Exam.pdf", "Desktop/Bocconi/Exams", .high),
            ("Downloads/ubuntu-25.10-desktop-amd64.iso", "Desktop/ISOs", .high),
        ]
        for (item, folder, atLeast) in expected {
            let proposal = plan.proposal(for: desktop.path(item))
            XCTAssertEqual(destination(proposal), desktop.path(folder), item)
            XCTAssertGreaterThanOrEqual(proposal?.confidence ?? .low, atLeast, item)
        }
    }

    func testLooseFoldersAreFiledToo() {
        let plan = desktop.plan()
        let expected = [
            "Desktop/macro": "Desktop/Bocconi/Macroeconomics",
            "Desktop/adv math": "Desktop/Bocconi/Mathematics",
            "Desktop/Computer Programming": "Desktop/Bocconi/Computer Science",
            "Desktop/Exam_2025_12_16": "Desktop/Bocconi/Exams",
        ]
        for (item, folder) in expected {
            let proposal = plan.proposal(for: desktop.path(item))
            XCTAssertEqual(destination(proposal), desktop.path(folder), item)
            XCTAssertGreaterThanOrEqual(proposal?.confidence ?? .low, .medium, item)
        }
    }

    /// "mocks" fits two subfolders of Bocconi about equally well. The plan does not pick
    /// one at random: it proposes Bocconi itself, and says it is less sure.
    func testTornBetweenTwoSubfoldersProposesTheirParent() {
        let proposal = desktop.plan().proposal(for: desktop.path("Desktop/mocks"))
        XCTAssertEqual(destination(proposal), desktop.path("Desktop/Bocconi"))
        XCTAssertEqual(proposal?.confidence, .medium)
    }

    func testWhatNothingExplainsStaysWhereItIs() {
        let plan = desktop.plan()
        for item in [
            "Desktop/AOS.pdf", "Desktop/AOS 2.pdf", "Desktop/BFIS_Tabella_3_campione_653.xlsx",
            "Desktop/301909043599.pdf", "Desktop/301909043599.stcodes",
            "Desktop/2027 Cooperator Fee & Reimbursement Disclosure.pdf",
            "Desktop/Mario_Rossi_1234567", "Desktop/Mario_Rossi_1234567 3",
            "Downloads/paper_regulatory_fragmentation.pdf",
        ] {
            let proposal = plan.proposal(for: desktop.path(item))
            XCTAssertEqual(proposal?.action, .keep, item)
            XCTAssertEqual(proposal?.reason, .uncertain, item)
        }
    }

    /// The owner's name is on CVs, cover letters and submissions alike. If it counted,
    /// a folder named after him would look like it belongs with the CVs.
    func testTheOwnersNameSaysNothing() {
        let item = desktop.path("Desktop/Mario_Rossi_1234567")
        let snapshot = desktop.snapshot()

        // Only the main folders: the other copies of this folder are loose items themselves.
        let anchors = desktop.anchors
        func filed(_ candidate: Candidate) -> Bool { anchors.contains { Paths.isInside(candidate.folder, $0) } }

        let naive = Sorter(snapshot: snapshot, config: desktop.config, memory: Memory()).rank(item).first(where: filed)
        XCTAssertEqual(naive?.folder, desktop.path("Desktop/CVs"))
        XCTAssertEqual(naive?.sharedWords, ["rossi"])

        let informed = Sorter(snapshot: snapshot, config: desktop.config, memory: MessyDesktop.owner).rank(item).first(where: filed)
        XCTAssertEqual(informed?.sharedWords, [])
        XCTAssertEqual(desktop.plan().proposal(for: item)?.action, .keep)
    }

    // MARK: - The three corrections of 19 December

    /// `.Rhistory` names the project it was written for; `.RData` says nothing and follows it.
    func testServiceFilesFollowTheirProject() {
        let plan = desktop.plan()
        let history = plan.proposal(for: desktop.path("Desktop/.Rhistory"))
        XCTAssertEqual(destination(history), desktop.path("Desktop/LSE"))
        XCTAssertGreaterThanOrEqual(history?.confidence ?? .low, .medium)

        let data = plan.proposal(for: desktop.path("Desktop/.RData"))
        XCTAssertEqual(destination(data), desktop.path("Desktop/LSE"))
        XCTAssertEqual(data?.reason, .companion(of: desktop.path("Desktop/.Rhistory")))
        XCTAssertEqual(data?.kind, .service)
    }

    /// Nothing on the disk says that LSE belongs under Research Assistant. The model leaves
    /// it alone until it is told once; after that it knows.
    func testAFolderOnlyThePersonCanPlaceIsRemembered() {
        let item = desktop.path("Desktop/LSE")
        let target = desktop.path("Desktop/Research Assistant")
        let before = desktop.plan().proposal(for: item)
        XCTAssertEqual(before?.action, .keep)
        XCTAssertEqual(before?.reason, .uncertain)

        var memory = MessyDesktop.owner
        let sorter = Sorter(snapshot: desktop.snapshot(), config: desktop.config, memory: memory)
        memory.learn(features: sorter.features(of: item), chosen: target)

        let after = desktop.plan(memory: memory).proposal(for: item)
        XCTAssertEqual(destination(after), target)
        XCTAssertEqual(after?.confidence, .high)
        XCTAssertEqual(after?.reason, .remembered)
    }

    func testScreenshotsWaitForAHabitThenFollowIt() {
        let shots = desktop.snapshot().children(of: desktop.path("Desktop")).filter {
            ItemKind.detect(name: $0.name, isDirectory: $0.isDirectory) == .screenshot
        }
        XCTAssertEqual(shots.count, 4)

        let before = desktop.plan()
        for shot in shots {
            XCTAssertEqual(before.proposal(for: shot.path)?.action, .keep)
            XCTAssertEqual(before.proposal(for: shot.path)?.reason, .needsHabit(.screenshot))
        }

        var memory = MessyDesktop.owner
        memory.setHabit(Habit(kind: .screenshot, action: .trash))
        let after = desktop.plan(memory: memory)
        for shot in shots {
            XCTAssertEqual(after.proposal(for: shot.path)?.action, .trash)
            XCTAssertEqual(after.proposal(for: shot.path)?.reason, .habit(.screenshot))
        }
    }

    // MARK: - Kinds and companions

    func testKindsAreRecognised() {
        let plan = desktop.plan()
        let lock = plan.proposal(for: desktop.path("Desktop/~$nors_vs_transplants_plot.docx"))
        XCTAssertEqual(lock?.action, .trash)
        XCTAssertEqual(lock?.reason, .temporaryFile)
        XCTAssertEqual(lock?.confidence, .medium)

        let partial = plan.proposal(for: desktop.path("Downloads/Unconfirmed 4821.crdownload"))
        XCTAssertEqual(partial?.action, .keep)
        XCTAssertEqual(partial?.reason, .inProgress)

        for installer in ["Desktop/Cluely 2.1.47-universal.dmg", "Downloads/Zoom.pkg"] {
            XCTAssertEqual(plan.proposal(for: desktop.path(installer))?.reason, .needsHabit(.installer), installer)
        }
        XCTAssertNil(plan.proposal(for: desktop.path("Desktop/.DS_Store")))
    }

    func testAnArchiveStaysWithTheFolderExtractedFromIt() {
        let proposal = desktop.plan().proposal(for: desktop.path("Desktop/Mario_Rossi_1234567.zip"))
        XCTAssertEqual(proposal?.action, .keep)
        XCTAssertEqual(proposal?.reason, .archiveOfFolder(desktop.path("Desktop/Mario_Rossi_1234567")))
    }

    // MARK: - Projects stay in one piece

    func testNothingIsSortedIntoAProjectAndProjectsAreNotOpened() {
        let snapshot = desktop.snapshot()
        XCTAssertEqual(snapshot.node(desktop.path("Desktop/Projects/Rota"))?.isAtomic, true)
        XCTAssertEqual(snapshot.node(desktop.path("Desktop/Projects/Verto"))?.isAtomic, true)
        XCTAssertNil(snapshot.node(desktop.path("Desktop/Projects/Rota/Package.swift")))

        let projects = desktop.path("Desktop/Projects")
        for proposal in desktop.plan().proposals {
            if let directory = destination(proposal) {
                XCTAssertFalse(Paths.isInside(directory, projects) && directory != projects, proposal.item)
            }
            XCTAssertFalse(Paths.isInside(proposal.item, projects), proposal.item)
        }
    }

    func testTheMainFoldersThemselvesAreNeverProposals() {
        let plan = desktop.plan()
        for anchor in desktop.anchors {
            XCTAssertNil(plan.proposal(for: anchor))
        }
    }
}
