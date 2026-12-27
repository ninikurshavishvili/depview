import Foundation

/// Every failure depview reports, each with a message and a hint for fixing it.
public enum DepViewError: LocalizedError, Equatable, Sendable {
    case folderNotFound(path: String)
    case noPackageManifest(path: String)
    case swiftNotFound
    case swiftCommandFailed(output: String)
    case unreadableOutput
    case packageNotFound(name: String, suggestions: [String])
    case cannotWriteFile(path: String)
    case noProject(path: String)
    case severalProjects(path: String, names: [String])
    case unreadableProject(path: String)
    case derivedDataNotFound(path: String)
    case unreadablePodfileLock(path: String)
    case invalidMappingTable(reason: String)
    case noPodfileLock(path: String)
    /// `depview migrate --fail-on` found pods with one of the statuses.
    case podsWithStatus([MigrationStatus], pods: [String])
    /// `depview open` wrote the page, but no browser opened it.
    case cannotOpenPage(path: String)

    public var message: String {
        switch self {
        case .folderNotFound(let path): "No folder at \(path)."
        case .noPackageManifest(let path): "No Package.swift in \(path)."
        case .swiftNotFound: "The swift command wasn't found."
        case .swiftCommandFailed(let output): "SwiftPM couldn't read the package:\n\(output)"
        case .unreadableOutput: "SwiftPM printed a dependency list depview can't read."
        case .packageNotFound(let name, _): "No package named \(name) in the dependency graph."
        case .cannotWriteFile(let path): "Couldn't write \(path)."
        case .noProject(let path): "No Package.swift or Xcode project in \(path)."
        case .severalProjects(let path, let names): "\(path) has several Xcode projects: \(names.joined(separator: ", "))."
        case .unreadableProject(let path): "Couldn't read \(path)."
        case .derivedDataNotFound(let path): "No resolved packages in \(path)."
        case .unreadablePodfileLock(let path): "Couldn't read \(path) as a Podfile.lock."
        case .invalidMappingTable(let reason): "depview's list of pods with a Swift package is broken: \(reason)."
        case .noPodfileLock(let path): "No Podfile.lock in \(path)."
        case .podsWithStatus(let statuses, let pods):
            "\(pods.count) \(pods.count == 1 ? "pod is" : "pods are") \(statuses.map(\.title).joined(separator: " or ")): \(pods.joined(separator: ", "))."
        case .cannotOpenPage(let path): "Couldn't open a browser. The page is in \(path)"
        }
    }

    /// How to fix it. Not optional, so a new case can't be added without one.
    public var hint: String {
        switch self {
        case .folderNotFound: "Check the path, or run depview from inside the project folder."
        case .noPackageManifest: "Pass the folder that contains Package.swift."
        case .swiftNotFound: "Install Xcode, then run: xcode-select --install"
        case .swiftCommandFailed: "Fix the error above. swift package resolve in that folder shows SwiftPM's full output."
        case .unreadableOutput: "Please open an issue with your Swift version (swift --version)."
        case .packageNotFound(_, let suggestions) where suggestions.isEmpty:
            "Run depview tree to see every package's name."
        case .packageNotFound(_, let suggestions): "Did you mean \(suggestions.joined(separator: ", "))?"
        case .cannotWriteFile: "Check that the folder exists and that you can write to it."
        case .noProject: "Pass a folder with Package.swift, an .xcodeproj, an .xcworkspace or a Podfile.lock."
        case .severalProjects(let path, let names):
            "Pass the one you want, e.g. \(URL(fileURLWithPath: path).appendingPathComponent(names[0]).path)"
        case .unreadableProject: "Check that Xcode can open it, then try again."
        case .derivedDataNotFound:
            "Pass the folder you gave xcodebuild -derivedDataPath, after its packages are resolved."
        case .unreadablePodfileLock:
            "Pass the Podfile.lock that pod install writes next to the Podfile. If there isn't one, run pod install."
        case .invalidMappingTable: "This is a bug in depview. Please open an issue at https://github.com/ninikurshavishvili/depview/issues"
        case .noPodfileLock:
            "depview migrate reads the Podfile.lock that pod install writes. Pass the folder it's in, or run pod install first."
        case .podsWithStatus: "The report says what to do about each. To allow them, change --fail-on."
        case .cannotOpenPage: "Open that file in a browser yourself, or choose where to write it with --output."
        }
    }

    /// 1 when something the user gave needs fixing, like a path or a package name;
    /// 2 when a tool depview runs failed. Argument Parser uses 64 for a wrong command line.
    public var exitCode: Int32 {
        switch self {
        case .folderNotFound, .noPackageManifest, .packageNotFound, .cannotWriteFile, .noProject,
             .severalProjects, .unreadableProject, .derivedDataNotFound, .unreadablePodfileLock, .noPodfileLock,
             .podsWithStatus:
            1
        case .swiftNotFound, .swiftCommandFailed, .unreadableOutput, .invalidMappingTable, .cannotOpenPage:
            2
        }
    }

    public var recoverySuggestion: String? { hint }

    public var errorDescription: String? { "\(message)\nHint: \(hint)" }
}
