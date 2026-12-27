import Foundation
import Testing
@testable import DepViewCore

/// A MyApp folder in a new temporary folder, with `text` as its Podfile.lock.
struct PodsLoaderTests {
    @Test func aDirectPodIsAChildOfTheRoot() throws {
        let folder = try podsProject("pods-tiny")
        defer { removePodsProject(folder) }
        let graph = try PodsLoader().load(from: folder)

        let root = try #require(graph.nodes[graph.rootID])
        #expect(root.name == "MyApp")
        #expect(root.children == ["Alamofire", "AlamofireImage", "SnapKit"])
        let alamofire = try #require(graph.nodes["Alamofire"])
        #expect(alamofire.version == "5.8.1")
        #expect(alamofire.pin == .release)
        #expect(!alamofire.isLocal)
        #expect(alamofire.isPod)
        // The root is the project, not a pod.
        #expect(!root.isPod)
        #expect(graph.nodes["AlamofireImage"]?.children == ["Alamofire"])
    }

    @Test func readsTheLockFileOrItsFolder() throws {
        let folder = try podsProject("pods-tiny")
        defer { removePodsProject(folder) }
        let fromFolder = try PodsLoader().load(from: folder)
        let fromFile = try PodsLoader().load(from: folder.appendingPathComponent("Podfile.lock"))
        #expect(fromFolder.rootID == fromFile.rootID)
        #expect(fromFolder.nodes == fromFile.nodes)
    }

    @Test func aPathPodIsLocalWithNoPin() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let myLib = try #require(try PodsLoader().load(from: folder).nodes["MyLib"])
        #expect(myLib.isLocal)
        #expect(myLib.pin == nil)
        #expect(myLib.version == nil)
        #expect(myLib.url == folder.deletingLastPathComponent().appendingPathComponent("MyLib").path)
        #expect(myLib.children == ["SnapKit"])
    }

    // US-01/AC9. CocoaPods copies :path from the Podfile to the lock file as it's written, "~" included.
    @Test(arguments: [
        ("/Users/name/Work/MyLib", "/Users/name/Work/MyLib"),
        ("/Users/name/App/../MyLib/", "/Users/name/MyLib"),
        ("~/Work/MyLib", NSHomeDirectory() + "/Work/MyLib"),
    ])
    func aPathOutsideTheProjectIsUsedAsItIs(path: String, expected: String) throws {
        let folder = try podsProject(lockFile: localPod(at: path))
        defer { removePodsProject(folder) }
        let myLib = try #require(try PodsLoader().load(from: folder).nodes["MyLib"])
        #expect(myLib.isLocal)
        #expect(myLib.url == expected)
    }

    @Test(arguments: [("Modules/MyLib", "Modules/MyLib"), ("./MyLib", "MyLib"), ("Modules/~MyLib", "Modules/~MyLib")])
    func aRelativePathStartsAtTheProject(path: String, expected: String) throws {
        let folder = try podsProject(lockFile: localPod(at: path))
        defer { removePodsProject(folder) }
        let myLib = try #require(try PodsLoader().load(from: folder).nodes["MyLib"])
        #expect(myLib.url == folder.appendingPathComponent(expected).path)
    }

    @Test func aBranchPodKeepsItsCommit() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let foo = try #require(try PodsLoader().load(from: folder).nodes["Foo"])
        #expect(foo.pin == .branch)
        #expect(foo.version == "main")
        #expect(foo.versionText == "branch main")
        #expect(foo.commit == "0687f71c3e5b2a9d8f6e4c1b7a0d9e8f2c5b3a14")
        #expect(foo.url == "https://github.com/acme/Foo.git")
    }

    @Test func aCommitPodShowsTheShortCommit() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let bar = try #require(try PodsLoader().load(from: folder).nodes["Bar"])
        #expect(bar.pin == .commit)
        #expect(bar.versionText == "commit 9f2c1e7")
        #expect(bar.commit == "9f2c1e7d4b8a6f3e2d1c0b9a8f7e6d5c4b3a2f1e")
    }

    @Test func aTagPodIsARelease() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let baz = try #require(try PodsLoader().load(from: folder).nodes["Baz"])
        #expect(baz.pin == .release)
        #expect(baz.version == "2.1.0")
        #expect(baz.url == "https://github.com/acme/Baz.git")
    }

    @Test func quotedEntriesGiveTheSameGraph() throws {
        // One folder for both, since the root's url is the folder.
        let folder = try podsProject("pods-quoted")
        defer { removePodsProject(folder) }
        let fromQuoted = try PodsLoader().load(from: folder)
        try Data(try lockFile("pods-tiny").utf8).write(to: folder.appendingPathComponent("Podfile.lock"))
        let fromPlain = try PodsLoader().load(from: folder)
        #expect(fromQuoted.nodes == fromPlain.nodes)
    }

    @Test func theSameFileGivesTheSameGraph() throws {
        let folder = try podsProject("pods-external")
        defer { removePodsProject(folder) }
        let first = try PodsLoader().load(from: folder)
        let second = try PodsLoader().load(from: folder)
        #expect(first.nodes == second.nodes)
        #expect(TreeRenderer().render(first) == TreeRenderer().render(second))
    }

    // With subspecs apart, a dependency on the pod itself means its subspecs in PODS.
    @Test func aDependencyOnAPodWithSubspecsMeansItsSubspecs() throws {
        let folder = try podsProject(lockFile: """
            PODS:
              - App (1.0.0):
                - Kit
              - Kit/Core (2.0.0)
              - Kit/UI (2.0.0):
                - Kit/Core

            DEPENDENCIES:
              - App (from `.`)

            EXTERNAL SOURCES:
              App:
                :path: "."
            """)
        defer { removePodsProject(folder) }
        let graph = try PodsLoader(keepsSubspecs: true).load(from: folder)
        #expect(graph.nodes["App"]?.children == ["Kit/Core", "Kit/UI"])
    }

    // Firebase/Analytics needs Firebase/Core, which needs FirebaseAnalytics: only that last
    // one is another pod.
    @Test func subspecsShowAsTheirPod() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let graph = try PodsLoader().load(from: folder)

        #expect(graph.nodes[graph.rootID]?.children == ["Firebase"])
        let firebase = try #require(graph.nodes["Firebase"])
        #expect(firebase.version == "10.18.0")
        #expect(firebase.children == ["FirebaseAnalytics", "FirebaseCore", "FirebaseCrashlytics"])
        #expect(graph.nodes["FirebaseAnalytics"]?.children == ["FirebaseCore", "GoogleAppMeasurement", "GoogleUtilities"])
        #expect(graph.nodes["GoogleUtilities"]?.children == ["PromisesObjC"])
        #expect(graph.nodes.keys.allSatisfy { !$0.contains("/") })
    }

    @Test func keepsSubspecsApartWhenAsked() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let graph = try PodsLoader(keepsSubspecs: true).load(from: folder)

        #expect(graph.nodes[graph.rootID]?.children == ["Firebase/Analytics", "Firebase/Crashlytics"])
        #expect(graph.nodes["Firebase/Core"]?.children == ["Firebase/CoreOnly", "FirebaseAnalytics"])
        #expect(graph.nodes["Firebase"] == nil)
        #expect(graph.nodes.count == 15)  // the 14 entries in PODS, and the root
    }

    @Test func licensesComeFromThePodsFolder() throws {
        let folder = try podsProject("pods-firebase")
        defer { removePodsProject(folder) }
        let core = folder.appendingPathComponent("Pods/FirebaseCore")
        try FileManager.default.createDirectory(at: core, withIntermediateDirectories: true)
        try Data("Apache License\nVersion 2.0, January 2004".utf8).write(to: core.appendingPathComponent("LICENSE"))
        let graph = try PodsLoader().load(from: folder)
        #expect(graph.nodes["FirebaseCore"]?.license == "Apache-2.0")
        #expect(graph.nodes["PromisesObjC"]?.license == nil)
    }

    @Test func aFileThatIsntALockFileThrows() throws {
        let folder = try podsProject("pods-invalid")
        defer { removePodsProject(folder) }
        let file = folder.appendingPathComponent("Podfile.lock")
        #expect(throws: DepViewError.unreadablePodfileLock(path: file.path)) {
            try PodsLoader().load(from: folder)
        }
    }

    @Test func aFolderWithoutALockFileThrows() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: DepViewError.unreadablePodfileLock(path: folder.appendingPathComponent("Podfile.lock").path)) {
            try PodsLoader().load(from: folder)
        }
    }
}

/// A Podfile.lock with one pod, MyLib, from the folder `path`.
private func localPod(at path: String) -> String {
    """
    PODS:
      - MyLib (1.0.0)

    DEPENDENCIES:
      - MyLib (from `\(path)`)

    EXTERNAL SOURCES:
      MyLib:
        :path: "\(path)"

    COCOAPODS: 1.16.2
    """
}
