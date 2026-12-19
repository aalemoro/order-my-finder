import Foundation

/// Turns file names and text into the words the model compares.
public enum Tokenizer {
    /// Words too common to say anything about where a file belongs (English and Italian).
    static let stopwords: Set<String> = [
        "the", "of", "and", "for", "a", "an", "to", "in", "at", "on", "by", "with", "from",
        "di", "e", "il", "la", "lo", "le", "per", "del", "della", "dei", "con", "da", "un", "una",
        "v", "final", "new", "copy", "copia", "en", "it", "pm", "am", "vs",
    ]

    public struct Run: Equatable {
        /// Lowercase, without accents.
        public var text: String
        public var isDigits: Bool
        /// As written, without accents.
        public var original: String
    }

    /// Splits text into lowercase runs of letters or digits. A run ends at any other
    /// character, where letters meet digits, and at a camelCase boundary.
    public static func runs(_ text: String) -> [Run] {
        var out: [Run] = []
        var current: [Character] = []
        var digits = false
        var lastWasLower = false

        func flush() {
            guard !current.isEmpty else { return }
            let original = String(current)
            out.append(Run(text: original.lowercased(), isDigits: digits, original: original))
            current.removeAll(keepingCapacity: true)
        }

        for character in stripDiacritics(text) {
            if character.isASCII, character.isNumber {
                if !current.isEmpty, !digits { flush() }
                digits = true
                current.append(character)
                lastWasLower = false
            } else if character.isLetter {
                if !current.isEmpty, digits || (lastWasLower && character.isUppercase) { flush() }
                digits = false
                current.append(character)
                lastWasLower = character.isLowercase
            } else {
                flush()
                lastWasLower = false
            }
        }
        flush()
        return out
    }

    /// The words of a text as the model sees them: stop words and `ignored` words removed,
    /// a plural "s" dropped, digit runs kept only when long enough to be an identifier.
    public static func words(_ text: String, ignoring ignored: Set<String> = []) -> [String] {
        var out: [String] = []
        for run in runs(text) {
            if run.isDigits {
                if run.text.count >= 5 { out.append("#" + run.text) }
                continue
            }
            if run.text.count < 2 || stopwords.contains(run.text) || ignored.contains(run.text) { continue }
            out.append(stem(run.text))
        }
        return out
    }

    public static func stem(_ word: String) -> String {
        if word.count >= 3, word.hasSuffix("s"), !word.hasSuffix("ss") { return String(word.dropLast()) }
        return word
    }

    /// Maps each stemmed word of a text back to the form it first appeared in, for display.
    public static func surfaceForms(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for run in runs(text) where !run.isDigits {
            let key = stem(run.text)
            if out[key] == nil { out[key] = run.text }
        }
        return out
    }

    /// Like `surfaceForms`, keeping capitals as written: "COI" stays "COI".
    public static func writtenForms(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for run in runs(text) where !run.isDigits {
            let key = stem(run.text)
            if out[key] == nil { out[key] = run.original }
        }
        return out
    }

    public static func stripDiacritics(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    /// Splits a file name into stem and lowercase extension. A dot file such as `.RData`
    /// has an empty stem; something after the last dot that does not look like an
    /// extension ("Report v1.2 final") is left in the stem.
    public static func split(name: String) -> (stem: String, ext: String) {
        if name.hasPrefix("."), !name.dropFirst().contains(".") {
            return ("", String(name.dropFirst()).lowercased())
        }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        let ext = name[name.index(after: dot)...]
        let looksLikeExtension = !ext.isEmpty && ext.count <= 10
            && ext.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard looksLikeExtension else { return (name, "") }
        return (String(name[..<dot]), ext.lowercased())
    }

    /// Removes what Finder and browsers add to the name of a copy: " 2", "(1)", " copy", " copia".
    public static func strippingCopySuffix(_ stem: String) -> String {
        var s = Substring(stem)

        func trimEnd() {
            while s.last == " " { s.removeLast() }
        }
        func isShortNumber(_ text: Substring, max: Int) -> Bool {
            !text.isEmpty && text.count <= max && text.allSatisfy { $0.isASCII && $0.isNumber }
        }

        if s.hasSuffix(")"), let open = s.lastIndex(of: "(") {
            let inner = s[s.index(after: open)..<s.index(before: s.endIndex)]
            if isShortNumber(inner, max: 3) {
                s = s[..<open]
                trimEnd()
            }
        }
        if let space = s.lastIndex(of: " "), isShortNumber(s[s.index(after: space)...], max: 2) {
            s = s[..<space]
            trimEnd()
        }
        let lower = s.lowercased()
        for word in [" copy", " copia"] where lower.hasSuffix(word) {
            s = s.dropLast(word.count)
            trimEnd()
            break
        }
        return s.isEmpty ? stem : String(s)
    }

    public static func hasCopySuffix(_ name: String, isDirectory: Bool) -> Bool {
        let stem = isDirectory ? name : split(name: name).stem
        return strippingCopySuffix(stem) != stem
    }
}
