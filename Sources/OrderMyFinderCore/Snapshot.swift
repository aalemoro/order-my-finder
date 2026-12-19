import Foundation

/// One file or folder as the engine sees it.
public struct Node: Hashable, Codable {
    public var path: String
    public var isDirectory: Bool
    /// A folder that works as one piece (a git repository, an Xcode project, an app):
    /// it can be moved whole, and nothing inside it is ever looked at or rearranged.
    public var isAtomic: Bool
    public var size: Int64
    public var modified: Date?

    public var name: String { Paths.name(path) }

    public init(path: String, isDirectory: Bool, isAtomic: Bool = false, size: Int64 = 0, modified: Date? = nil) {
        self.path = path
        self.isDirectory = isDirectory
        self.isAtomic = isAtomic
        self.size = size
        self.modified = modified
    }
}

/// A picture of the folders at one moment. The planner only ever reads a snapshot,
/// so a plan can be computed, shown and tested without touching the disk.
public struct Snapshot {
    public let nodes: [String: Node]
    private let childPaths: [String: [String]]
    /// Text found inside files, by path. Filled by the scanner for the formats it can read.
    public var texts: [String: String]

    public init(nodes: [Node], texts: [String: String] = [:]) {
        var byPath: [String: Node] = [:]
        var children: [String: [String]] = [:]
        for node in nodes {
            byPath[node.path] = node
            children[Paths.parent(node.path), default: []].append(node.path)
        }
        self.nodes = byPath
        self.childPaths = children.mapValues { $0.sorted() }
        self.texts = texts
    }

    public func node(_ path: String) -> Node? { nodes[path] }

    public func children(of path: String) -> [Node] {
        (childPaths[path] ?? []).compactMap { nodes[$0] }
    }
}
