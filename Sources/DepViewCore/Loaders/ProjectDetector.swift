import Foundation

/// What a path points at, and so which loader reads it.
public enum Project: Equatable, Sendable {
    /// A folder with Package.swift.
    case swiftPackage(URL)
    /// An .xcodeproj or .xcworkspace.
    case xcode(URL)
    /// A Podfile.lock with no Xcode project next to it: pods only.
    case cocoaPods(URL)
}

public enum ProjectDetector: Sendable {
    /// Package.swift wins over an Xcode project in the same folder, and a workspace
    /// wins over a project, because the workspace holds Package.resolved (e.g. with CocoaPods).
    /// A Podfile.lock alone is read when there's neither, or when it's the path given.
    public static func detect(_ url: URL) throws -> Project {
        if url.lastPathComponent == "Package.swift" {
            return try detect(url.deletingLastPathComponent())
        }
        let fileManager = FileManager.default
        if url.lastPathComponent == "Podfile.lock" {
            guard fileManager.fileExists(atPath: url.path) else {
                throw DepViewError.unreadablePodfileLock(path: url.path)
            }
            return .cocoaPods(url)
        }
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw DepViewError.folderNotFound(path: url.path)
        }
        if ["xcodeproj", "xcworkspace"].contains(url.pathExtension) {
            return .xcode(url)
        }
        if fileManager.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
            return .swiftPackage(url)
        }

        // By path, because that follows a link to a folder; the call that takes a URL doesn't.
        let contents = ((try? fileManager.contentsOfDirectory(atPath: url.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.map { url.appendingPathComponent($0) }
        for pathExtension in ["xcworkspace", "xcodeproj"] {
            let matches = contents.filter { $0.pathExtension == pathExtension }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            if matches.count == 1 {
                return .xcode(matches[0])
            }
            if matches.count > 1 {
                throw DepViewError.severalProjects(path: url.path, names: matches.map(\.lastPathComponent))
            }
        }
        let lockFile = url.appendingPathComponent("Podfile.lock")
        if fileManager.fileExists(atPath: lockFile.path) {
            return .cocoaPods(lockFile)
        }
        throw DepViewError.noProject(path: url.path)
    }

    /// The Podfile.lock for `depview migrate`: the path itself, or the one in the folder
    /// given, or next to the file, .xcodeproj or .xcworkspace given.
    public static func podfileLock(for url: URL) throws -> URL {
        let fileManager = FileManager.default
        if url.lastPathComponent == "Podfile.lock" {
            guard fileManager.fileExists(atPath: url.path) else {
                throw DepViewError.unreadablePodfileLock(path: url.path)
            }
            return url
        }
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            throw DepViewError.folderNotFound(path: url.path)
        }
        let isProject = ["xcodeproj", "xcworkspace"].contains(url.pathExtension)
        let folder = isFolder.boolValue && !isProject ? url : url.deletingLastPathComponent()
        let lockFile = folder.appendingPathComponent("Podfile.lock")
        guard fileManager.fileExists(atPath: lockFile.path) else {
            throw DepViewError.noPodfileLock(path: folder.path)
        }
        return lockFile
    }
}
