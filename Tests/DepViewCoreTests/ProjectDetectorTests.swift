import Foundation
import Testing
@testable import DepViewCore

struct ProjectDetectorTests {
    /// A temporary folder holding `items`: files for names ending in .swift or .lock, folders otherwise.
    private func folder(with items: [String]) throws -> URL {
        let folder = try temporaryFolder()
        for item in items {
            let url = folder.appendingPathComponent(item)
            if item.hasSuffix(".swift") || item.hasSuffix(".lock") {
                try Data().write(to: url)
            } else {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
        }
        return folder
    }

    private func describe(_ project: Project) -> String {
        switch project {
        case .swiftPackage(let folder): "package \(folder.lastPathComponent)"
        case .xcode(let project): "xcode \(project.lastPathComponent)"
        case .cocoaPods(let lockFile): "pods \(lockFile.deletingLastPathComponent().lastPathComponent)/\(lockFile.lastPathComponent)"
        }
    }

    @Test func swiftPackageFolder() throws {
        let folder = try folder(with: ["Package.swift"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "package \(folder.lastPathComponent)")
    }

    @Test func pathToPackageSwiftMeansItsFolder() throws {
        let folder = try folder(with: ["Package.swift"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = try ProjectDetector.detect(folder.appendingPathComponent("Package.swift"))
        #expect(describe(project) == "package \(folder.lastPathComponent)")
    }

    @Test func packageWinsOverAnExampleProject() throws {
        let folder = try folder(with: ["Package.swift", "Example.xcodeproj"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "package \(folder.lastPathComponent)")
    }

    @Test func folderWithOneProject() throws {
        let folder = try folder(with: ["App.xcodeproj", "App"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "xcode App.xcodeproj")
    }

    @Test func workspaceWinsOverItsProject() throws {
        let folder = try folder(with: ["App.xcodeproj", "App.xcworkspace", "Pods/Pods.xcodeproj"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "xcode App.xcworkspace")
    }

    @Test func pathToAProject() throws {
        let folder = try folder(with: ["App.xcodeproj"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder.appendingPathComponent("App.xcodeproj"))) == "xcode App.xcodeproj")
    }

    @Test func pathToAPodfileLock() throws {
        let folder = try folder(with: ["App.xcworkspace", "Podfile.lock"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = try ProjectDetector.detect(folder.appendingPathComponent("Podfile.lock"))
        #expect(describe(project) == "pods \(folder.lastPathComponent)/Podfile.lock")
    }

    // Its pods are merged into the workspace's graph instead.
    @Test func workspaceWinsOverItsPodfileLock() throws {
        let folder = try folder(with: ["App.xcworkspace", "App.xcodeproj", "Podfile.lock"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "xcode App.xcworkspace")
    }

    @Test func folderWithOnlyAPodfileLock() throws {
        let folder = try folder(with: ["Podfile.lock", "Pods"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(describe(try ProjectDetector.detect(folder)) == "pods \(folder.lastPathComponent)/Podfile.lock")
    }

    @Test func missingPodfileLockThrows() throws {
        let folder = try folder(with: ["App.xcworkspace"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let lockFile = folder.appendingPathComponent("Podfile.lock")
        #expect(throws: DepViewError.unreadablePodfileLock(path: lockFile.path)) {
            try ProjectDetector.detect(lockFile)
        }
    }

    // depview migrate

    @Test(arguments: [".", "App.xcworkspace", "App.xcodeproj", "Podfile", "Podfile.lock"])
    func podfileLockForAPathInItsFolder(_ item: String) throws {
        let folder = try folder(with: ["App.xcworkspace", "App.xcodeproj", "Podfile.lock"])
        defer { try? FileManager.default.removeItem(at: folder) }
        if item == "Podfile" { try Data().write(to: folder.appendingPathComponent("Podfile")) }
        let path = item == "." ? folder : folder.appendingPathComponent(item)
        #expect(try ProjectDetector.podfileLock(for: path) == folder.appendingPathComponent("Podfile.lock"))
    }

    @Test func noPodfileLockThrows() throws {
        let folder = try folder(with: ["Package.swift"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: DepViewError.noPodfileLock(path: folder.path)) {
            try ProjectDetector.podfileLock(for: folder)
        }
        #expect(throws: DepViewError.noPodfileLock(path: folder.path)) {
            try ProjectDetector.podfileLock(for: folder.appendingPathComponent("Package.swift"))
        }
    }

    @Test func podfileLockInAMissingFolderThrows() {
        #expect(throws: DepViewError.folderNotFound(path: "/no/such/folder")) {
            try ProjectDetector.podfileLock(for: URL(fileURLWithPath: "/no/such/folder"))
        }
    }

    @Test func severalProjectsThrows() throws {
        let folder = try folder(with: ["B.xcodeproj", "A.xcodeproj"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: DepViewError.severalProjects(path: folder.path, names: ["A.xcodeproj", "B.xcodeproj"])) {
            try ProjectDetector.detect(folder)
        }
    }

    @Test func folderWithNoProjectThrows() throws {
        let folder = try folder(with: ["README.md"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: DepViewError.noProject(path: folder.path)) {
            try ProjectDetector.detect(folder)
        }
    }

    @Test func missingFolderThrows() {
        let folder = URL(fileURLWithPath: "/no/such/folder")
        #expect(throws: DepViewError.folderNotFound(path: folder.path)) {
            try ProjectDetector.detect(folder)
        }
    }

    // Listing a folder doesn't follow a link by itself, so depview saw only the Podfile.lock.
    @Test func followsALinkToAFolder() throws {
        let demo = try DemoProject(pods: true)
        defer { demo.remove() }
        let link = demo.folder.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: demo.folder)
        #expect(try ProjectDetector.detect(link) == .xcode(link.appendingPathComponent("Demo.xcodeproj")))
    }
}
