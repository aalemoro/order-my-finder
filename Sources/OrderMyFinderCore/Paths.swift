import Foundation

/// Helpers for the absolute, slash-separated paths the engine works with.
/// A path never ends with a slash, except the root itself.
public enum Paths {
    public static func name(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }

    public static func parent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        if slash == path.startIndex { return "/" }
        return String(path[..<slash])
    }

    public static func join(_ directory: String, _ name: String) -> String {
        directory.hasSuffix("/") ? directory + name : directory + "/" + name
    }

    /// True when `path` is `root` or lies anywhere below it.
    public static func isInside(_ path: String, _ root: String) -> Bool {
        if path == root { return true }
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Expands `~`, removes `.` and `..`, and drops a trailing slash.
    public static func normalize(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        var result = URL(fileURLWithPath: expanded).standardizedFileURL.path
        while result.count > 1, result.hasSuffix("/") { result.removeLast() }
        return result
    }

    /// The deepest directory that contains both paths.
    public static func commonParent(_ a: String, _ b: String) -> String {
        let pa = a.split(separator: "/", omittingEmptySubsequences: false)
        let pb = b.split(separator: "/", omittingEmptySubsequences: false)
        var shared = 0
        while shared < min(pa.count, pb.count), pa[shared] == pb[shared] { shared += 1 }
        return pa[..<shared].joined(separator: "/")
    }

    /// A path shown to a person: relative to the first root that contains it.
    public static func display(_ path: String, relativeTo roots: [String]) -> String {
        for root in roots.sorted(by: { $0.count > $1.count }) where isInside(path, root) && path != root {
            return String(path.dropFirst(root.count + 1))
        }
        return path
    }
}
