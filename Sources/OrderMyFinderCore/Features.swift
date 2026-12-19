import Foundation

/// A sparse bag of weighted features. Keys are prefixed by what they describe:
/// `w:` a word, `p:` the beginning of a word, `x:` a file extension.
public typealias Vector = [String: Double]

enum Features {
    /// Word beginnings let "macro" meet "macroeconomics" and "math" meet "mathematics".
    static let prefixWeight = 0.3
    static let contentWeight = 0.4
    static let extensionWeight = 0.5

    static func add(_ words: [String], weight: Double = 1, to vector: inout Vector) {
        for word in words {
            vector["w:" + word, default: 0] += weight
            guard !word.hasPrefix("#"), word.count >= 4 else { continue }
            for length in 3...min(word.count, 6) {
                vector["p:" + String(word.prefix(length)), default: 0] += prefixWeight * weight
            }
        }
    }

    /// What a name says: its words, and for a file its extension.
    static func nameVector(name: String, isDirectory: Bool, ignoring ignored: Set<String>) -> Vector {
        var vector = Vector()
        if isDirectory {
            add(Tokenizer.words(Tokenizer.strippingCopySuffix(name), ignoring: ignored), to: &vector)
            return vector
        }
        let (stem, ext) = Tokenizer.split(name: name)
        add(Tokenizer.words(Tokenizer.strippingCopySuffix(stem), ignoring: ignored), to: &vector)
        if !ext.isEmpty { vector["x:" + ext, default: 0] += extensionWeight }
        return vector
    }

    /// What the text inside a file says: its fifty most frequent words, damped.
    static func contentVector(text: String, ignoring ignored: Set<String>) -> Vector {
        var counts: [String: Int] = [:]
        for word in Tokenizer.words(String(text.prefix(20_000)), ignoring: ignored) {
            counts[word, default: 0] += 1
        }
        let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(50)
        var vector = Vector()
        for (word, count) in top {
            add([word], weight: log1p(Double(count)) * contentWeight, to: &vector)
        }
        return vector
    }

    static func cosine(_ a: Vector, _ b: Vector) -> Double {
        if a.isEmpty || b.isEmpty { return 0 }
        let (small, large) = a.count <= b.count ? (a, b) : (b, a)
        var dot = 0.0
        for (key, value) in small {
            if let other = large[key] { dot += value * other }
        }
        if dot == 0 { return 0 }
        let normA = a.values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let normB = b.values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return normA > 0 && normB > 0 ? dot / (normA * normB) : 0
    }
}
