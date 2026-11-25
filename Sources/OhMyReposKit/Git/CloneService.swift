import Foundation

public enum CloneError: LocalizedError, Sendable {
    case destinationExists(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .destinationExists(let name):
            return "\(name) already exists in the clone folder"
        case .failed(let output):
            let lastLines = output
                .split(separator: "\n")
                .suffix(2)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return lastLines.isEmpty ? "git clone failed" : "git clone failed — \(lastLines)"
        }
    }
}

/// Clones repositories with /usr/bin/git, always off the main actor so the
/// UI never freezes while git works.
public enum CloneService {

    /// Default clone root: `~/OpenProjects` when it exists (the user's
    /// convention), otherwise `~/Projects` (created on demand).
    public static var defaultRoot: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let openProjects = home.appendingPathComponent("OpenProjects", isDirectory: true)
        if FileManager.default.fileExists(atPath: openProjects.path) {
            return openProjects
        }
        return home.appendingPathComponent("Projects", isDirectory: true)
    }

    /// Human-readable name for menus and messages.
    public static var defaultRootName: String {
        defaultRoot.lastPathComponent == "OpenProjects" ? "~/OpenProjects" : "~/Projects"
    }

    public static func ensureDefaultRoot() throws -> URL {
        let root = defaultRoot
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Clone destination: the repo's bare name inside the root
    /// (what `git clone` itself would create).
    public static func destination(for repo: Repo, root: URL) -> URL {
        let name = repo.nameWithOwner.split(separator: "/").last.map(String.init) ?? repo.nameWithOwner
        return root.appendingPathComponent(name, isDirectory: true)
    }

    public static func clone(_ repo: Repo, into destination: URL, shallow: Bool) async throws -> URL {
        if FileManager.default.fileExists(atPath: destination.path) {
            throw CloneError.destinationExists(destination.lastPathComponent)
        }
        // Process work must leave the main actor; waitUntilExit would freeze the UI.
        return try await Task.detached(priority: .userInitiated) { () -> URL in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            var arguments = ["clone"]
            if shallow {
                arguments += ["--depth", "1"]
            }
            arguments += ["--", repo.url, destination.path]
            process.arguments = arguments

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
            } catch {
                throw CloneError.failed(error.localizedDescription)
            }

            // Drain while waiting: readDataToEndOfFile blocks until EOF, so a
            // chatty git can never deadlock on a full pipe buffer.
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                throw CloneError.failed(output)
            }
            return destination
        }.value
    }
}
