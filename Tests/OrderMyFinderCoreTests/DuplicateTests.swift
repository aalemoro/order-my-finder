import XCTest
@testable import OrderMyFinderCore

final class DuplicateTests: XCTestCase {
    private var desktop: MessyDesktop!

    override func setUpWithError() throws {
        desktop = try MessyDesktop()
    }

    override func tearDown() {
        desktop.remove()
    }

    /// `AOS.pdf` and `AOS 2.pdf` look like a file and its copy. They are two different documents.
    func testASimilarNameIsNotADuplicate() {
        let involved = desktop.duplicates().flatMap { [$0.keep] + $0.remove }
        XCTAssertFalse(involved.contains(desktop.path("Desktop/AOS.pdf")))
        XCTAssertFalse(involved.contains(desktop.path("Desktop/AOS 2.pdf")))
    }

    func testIdenticalFilesKeepTheCleanName() {
        let groups = desktop.duplicates()
        XCTAssertTrue(groups.contains(DuplicateGroup(
            keep: desktop.path("Desktop/Rossi_1234567_submission.zip"),
            remove: [desktop.path("Desktop/Rossi_1234567_submission (1).zip")],
            isDirectory: false, bytes: 14)))
    }

    func testTheSameFileInTwoInboxesIsFoundOnce() {
        let group = desktop.duplicates().first { $0.keep.hasSuffix("/Rossi_CV.pdf") }
        XCTAssertEqual(group?.keep, desktop.path("Desktop/Rossi_CV.pdf"))
        XCTAssertEqual(group?.remove, [desktop.path("Downloads/Rossi_CV.pdf")])
    }

    /// Three folders with the same name and " 2", " 3" after it: the second is a copy,
    /// the third has one more file and is a different version.
    func testAFolderIsADuplicateOnlyWhenEveryFileMatches() {
        let groups = desktop.duplicates().filter(\.isDirectory)
        XCTAssertEqual(groups, [DuplicateGroup(
            keep: desktop.path("Desktop/Mario_Rossi_1234567"),
            remove: [desktop.path("Desktop/Mario_Rossi_1234567 2")],
            isDirectory: true, bytes: 32)])
    }

    /// Files inside a folder are part of it. The third submission shares two files with the
    /// first, and neither of them is offered for removal.
    func testFilesInsideFoldersAreNeverRemoved() {
        let groups = desktop.duplicates()
        XCTAssertEqual(groups.count, 3)
        for group in groups {
            for path in group.remove {
                XCTAssertTrue(desktop.inboxes.contains(Paths.parent(path)), path)
            }
        }
    }

    /// A copy that is already filed is the one to keep, whatever the loose one is called.
    func testTheFiledCopyIsKept() throws {
        let filed = desktop.path("Desktop/Bocconi/Exams/Exam rules.pdf")
        let loose = desktop.path("Desktop/A rules.pdf")
        try FileManager.default.copyItem(atPath: filed, toPath: loose)
        let group = desktop.duplicates().first { $0.remove.contains(loose) }
        XCTAssertEqual(group?.keep, filed)
    }

    func testDuplicatesBecomeTrashProposalsAndAreNotSorted() {
        let plan = desktop.plan()
        let copy = plan.proposal(for: desktop.path("Desktop/Mario_Rossi_1234567 2"))
        XCTAssertEqual(copy?.action, .trash)
        XCTAssertEqual(copy?.reason, .duplicate(of: desktop.path("Desktop/Mario_Rossi_1234567")))
        XCTAssertEqual(plan.proposals.filter { $0.item == desktop.path("Downloads/Rossi_CV.pdf") }.count, 1)
    }

    func testFingerprintMatchesThePublishedVectors() {
        let empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let long = "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        let longInput = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        XCTAssertEqual(Fingerprint.pure([]), empty)
        XCTAssertEqual(Fingerprint.pure(Array("abc".utf8)), abc)
        XCTAssertEqual(Fingerprint.pure(Array(longInput.utf8)), long)
        XCTAssertEqual(Fingerprint.of(Array("abc".utf8)), abc)
        // Lengths around the block boundary, where padding goes wrong if it is going to.
        for count in [55, 56, 57, 63, 64, 65, 119, 120, 128] {
            let bytes = [UInt8](repeating: 0x61, count: count)
            XCTAssertEqual(Fingerprint.pure(bytes), Fingerprint.of(bytes), "\(count) bytes")
        }
    }

    func testAFileFingerprintIsTheFingerprintOfItsBytes() throws {
        let path = desktop.path("Desktop/AOS.pdf")
        let bytes = Array(try Data(contentsOf: URL(fileURLWithPath: path)))
        XCTAssertEqual(Fingerprint.ofFile(atPath: path), Fingerprint.pure(bytes))
        XCTAssertNil(Fingerprint.ofFile(atPath: desktop.path("Desktop/not there.pdf")))
    }
}
