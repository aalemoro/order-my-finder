import XCTest
@testable import OrderMyFinderCore

final class TokenizerTests: XCTestCase {
    func testWordsOfAFileName() {
        XCTAssertEqual(Tokenizer.words("COI_extraction_results_6"), ["coi", "extraction", "result"])
        XCTAssertEqual(Tokenizer.words("Earnings_announcement_list_v1"), ["earning", "announcement", "list"])
        XCTAssertEqual(Tokenizer.words("Lecture 03 IS-LM"), ["lecture", "is", "lm"])
        XCTAssertEqual(Tokenizer.words("earningsLinker"), ["earning", "linker"])
        XCTAssertEqual(Tokenizer.words("RData"), ["rdata"])
    }

    func testLongNumbersAreIdentifiersAndShortOnesAreNoise() {
        XCTAssertEqual(Tokenizer.words("301909043599"), ["#301909043599"])
        XCTAssertEqual(Tokenizer.words("Exam_2025_12_16"), ["exam"])
        XCTAssertEqual(Tokenizer.words("Mario_Rossi_1234567"), ["mario", "rossi", "#1234567"])
    }

    func testAccentsCaseAndPluralsDoNotSeparateWords() {
        XCTAssertEqual(Tokenizer.words("Università"), Tokenizer.words("universita"))
        XCTAssertEqual(Tokenizer.words("CVs"), Tokenizer.words("cv"))
        XCTAssertEqual(Tokenizer.words("maths"), ["math"])
        XCTAssertEqual(Tokenizer.words("class"), ["class"])
    }

    func testStopWordsAndIgnoredWordsAreDropped() {
        XCTAssertEqual(Tokenizer.words("The state of the union"), ["state", "union"])
        XCTAssertEqual(Tokenizer.words("Mario Rossi Cover Letter", ignoring: ["mario", "rossi"]), ["cover", "letter"])
    }

    func testSplittingNames() {
        XCTAssertEqual(Tokenizer.split(name: "report.PDF").stem, "report")
        XCTAssertEqual(Tokenizer.split(name: "report.PDF").ext, "pdf")
        XCTAssertEqual(Tokenizer.split(name: ".RData").stem, "")
        XCTAssertEqual(Tokenizer.split(name: ".RData").ext, "rdata")
        XCTAssertEqual(Tokenizer.split(name: "ubuntu-24.04-desktop-amd64.iso").ext, "iso")
        XCTAssertEqual(Tokenizer.split(name: "Report v1.2 final").ext, "")
        XCTAssertEqual(Tokenizer.split(name: "Makefile").ext, "")
    }

    func testCopySuffixes() {
        XCTAssertEqual(Tokenizer.strippingCopySuffix("AOS 2"), "AOS")
        XCTAssertEqual(Tokenizer.strippingCopySuffix("submission (1)"), "submission")
        XCTAssertEqual(Tokenizer.strippingCopySuffix("notes copy"), "notes")
        XCTAssertEqual(Tokenizer.strippingCopySuffix("appunti copia 2"), "appunti")
        XCTAssertEqual(Tokenizer.strippingCopySuffix("Lecture 03 IS-LM"), "Lecture 03 IS-LM")
        XCTAssertEqual(Tokenizer.strippingCopySuffix("2"), "2")
        XCTAssertTrue(Tokenizer.hasCopySuffix("submission (1).zip", isDirectory: false))
        XCTAssertFalse(Tokenizer.hasCopySuffix("submission.zip", isDirectory: false))
        XCTAssertTrue(Tokenizer.hasCopySuffix("Mario_Rossi_1234567 2", isDirectory: true))
    }

    func testKinds() {
        XCTAssertEqual(ItemKind.detect(name: "Screenshot 2026-12-18 at 6.48.07 PM.png", isDirectory: false), .screenshot)
        XCTAssertEqual(ItemKind.detect(name: "Schermata 2026-12-18 alle 18.48.07.png", isDirectory: false), .screenshot)
        XCTAssertEqual(ItemKind.detect(name: "Screenshot analysis.xlsx", isDirectory: false), .regular)
        XCTAssertEqual(ItemKind.detect(name: "Screen Recording 2026-12-18 at 6.50.01 PM.mov", isDirectory: false), .screenRecording)
        XCTAssertEqual(ItemKind.detect(name: "~$report.docx", isDirectory: false), .temporary)
        XCTAssertEqual(ItemKind.detect(name: ".Rhistory", isDirectory: false), .service)
        XCTAssertEqual(ItemKind.detect(name: "Zoom.pkg", isDirectory: false), .installer)
        XCTAssertEqual(ItemKind.detect(name: "movie.mp4.crdownload", isDirectory: false), .partialDownload)
        XCTAssertEqual(ItemKind.detect(name: "Screenshots", isDirectory: true), .regular)
    }

    func testWhatCountsAsOnePiece() {
        XCTAssertTrue(FolderScanner.isAtomic(directoryName: "Rota", childNames: [".git", "Sources"]))
        XCTAssertTrue(FolderScanner.isAtomic(directoryName: "Verto", childNames: ["Verto.xcodeproj"]))
        XCTAssertTrue(FolderScanner.isAtomic(directoryName: "Keynote talk.key", childNames: []))
        XCTAssertTrue(FolderScanner.isAtomic(directoryName: "thesis", childNames: ["thesis.Rproj", "data"]))
        XCTAssertFalse(FolderScanner.isAtomic(directoryName: "Bocconi", childNames: ["Exams", "notes.pdf"]))
    }

    func testPaths() {
        XCTAssertEqual(Paths.name("/a/b/c.txt"), "c.txt")
        XCTAssertEqual(Paths.parent("/a/b/c.txt"), "/a/b")
        XCTAssertEqual(Paths.parent("/a"), "/")
        XCTAssertTrue(Paths.isInside("/a/b/c", "/a/b"))
        XCTAssertFalse(Paths.isInside("/a/bc", "/a/b"))
        XCTAssertEqual(Paths.commonParent("/a/b/c", "/a/b/d/e"), "/a/b")
        XCTAssertEqual(Paths.display("/home/me/Desktop/x.pdf", relativeTo: ["/home/me"]), "Desktop/x.pdf")
    }
}
