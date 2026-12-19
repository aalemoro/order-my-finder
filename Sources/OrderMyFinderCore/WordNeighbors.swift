import Foundation

/// Words related in meaning ("calculus" and "algebra"). The engine works without one;
/// on a Mac the app supplies the word embeddings that ship with the system.
public protocol WordNeighbors {
    /// Words close in meaning to `word`, each with a strength between 0 and 1.
    func neighbors(of word: String) -> [(word: String, strength: Double)]
}
