import AppKit
import Foundation
import NaturalLanguage
import OrderMyFinderCore
import PDFKit

/// Reads text out of PDFs and word-processor documents, on top of the plain-text reader.
/// Opening thousands of PDFs is slow, so files outside the places being tidied are read
/// only up to a budget; the loose files themselves are always read.
final class DocumentTextExtractor: TextExtractor {
    private let plain = PlainTextExtractor()
    private let always: Set<String>
    private var budget: Int
    private let lock = NSLock()

    init(always: Set<String>, budget: Int = 1500) {
        self.always = always
        self.budget = budget
    }

    func text(atPath path: String, ext: String, size: Int64) -> String? {
        if let text = plain.text(atPath: path, ext: ext, size: size) { return text }
        guard ["pdf", "docx", "doc", "rtf", "odt"].contains(ext), size > 0, size <= 20_000_000,
              LocalFile.isOnDisk(path) else { return nil }
        if !always.contains(Paths.parent(path)) {
            lock.lock()
            let allowed = budget > 0
            if allowed { budget -= 1 }
            lock.unlock()
            if !allowed { return nil }
        }
        let url = URL(fileURLWithPath: path)
        if ext == "pdf" {
            guard let document = PDFDocument(url: url) else { return nil }
            var out = ""
            for index in 0..<min(document.pageCount, 3) {
                if let text = document.page(at: index)?.string { out += text + "\n" }
                if out.count > 20_000 { break }
            }
            return out.isEmpty ? nil : out
        }
        guard let attributed = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) else { return nil }
        let text = attributed.string
        return text.isEmpty ? nil : String(text.prefix(20_000))
    }
}

/// Related words from the word embeddings that ship with macOS (English and Italian).
/// Nothing is downloaded and nothing leaves the Mac.
final class SystemWordNeighbors: WordNeighbors {
    static let shared = SystemWordNeighbors()

    private let embeddings: [NLEmbedding]
    private var cache: [String: [(word: String, strength: Double)]] = [:]
    private let lock = NSLock()

    init() {
        embeddings = [NLLanguage.english, NLLanguage.italian].compactMap { NLEmbedding.wordEmbedding(for: $0) }
    }

    var isAvailable: Bool { !embeddings.isEmpty }

    func neighbors(of word: String) -> [(word: String, strength: Double)] {
        lock.lock()
        defer { lock.unlock() }
        if let known = cache[word] { return known }
        var out: [(word: String, strength: Double)] = []
        for embedding in embeddings where embedding.contains(word) {
            for (neighbor, distance) in embedding.neighbors(for: word, maximumCount: 25) where distance < 1.0 {
                out.append((word: neighbor, strength: 1 - distance / 2))
            }
            if !out.isEmpty { break }
        }
        cache[word] = out
        return out
    }
}
