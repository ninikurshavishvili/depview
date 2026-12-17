import Foundation
import Testing
@testable import DepViewCore

/// The text of `Fixtures/<name>.lock`.
func lockFile(_ name: String) throws -> String {
    String(decoding: try fixture(name, withExtension: "lock"), as: UTF8.self)
}

struct PodfileLockTests {
    @Test func readsKeysListsAndMaps() throws {
        let value = try #require(PodfileLock.parse("""
            PODS:
              - Alamofire (5.8.1)
              - AlamofireImage (4.3.0):
                - Alamofire (~> 5.8)

            EXTERNAL SOURCES:
              MyLib:
                :path: "../MyLib"

            COCOAPODS: 1.15.2
            """))
        #expect(value == .map([
            .init(key: "PODS", value: .list([
                .text("Alamofire (5.8.1)"),
                .map([.init(key: "AlamofireImage (4.3.0)", value: .list([.text("Alamofire (~> 5.8)")]))]),
            ])),
            .init(key: "EXTERNAL SOURCES", value: .map([
                .init(key: "MyLib", value: .map([.init(key: ":path", value: .text("../MyLib"))])),
            ])),
            .init(key: "COCOAPODS", value: .text("1.15.2")),
        ]))
    }

    @Test func readsQuotedText() throws {
        let value = try #require(PodfileLock.parse(#"""
            PODS:
              - "GoogleUtilities/NSData+zlib (7.12.0)":
                - 'Pod''s Name (1.0)'
              - "Escaped \"quote\" and \\ (1.0)"
            "PODFILE CHECKSUM": 'abc: def'
            """#))
        #expect(value == .map([
            .init(key: "PODS", value: .list([
                .map([.init(key: "GoogleUtilities/NSData+zlib (7.12.0)", value: .list([.text("Pod's Name (1.0)")]))]),
                .text(#"Escaped "quote" and \ (1.0)"#),
            ])),
            .init(key: "PODFILE CHECKSUM", value: .text("abc: def")),
        ]))
    }

    @Test func aKeyWithNothingBelowItIsEmpty() throws {
        let value = try #require(PodfileLock.parse("PODS:\n\nCOCOAPODS: 1.15.2\n"))
        #expect(value["PODS"]?.items == [])
        #expect(value["PODS"]?.entries == [])
    }

    @Test(arguments: [
        "PODS:\n  - A (1.0)\n    - B (1.0)",       // a line further right under an item with no colon
        "PODS:\n\t- A (1.0)",                      // a tab in the indent
        "PODS:\n  - \"A (1.0)",                    // no closing quote
        "PODS:\n  - \"A (1.0)\" extra",            // text after the closing quote
        "PODS:\n  - A (1.0)\n  B: c",              // a list and a map at one indent
        "PODS:\n    - A (1.0)\n  - B (1.0)",       // back to an indent that no block has
        "PODS:\n  - \"A \\n (1.0)\"",              // an escape CocoaPods doesn't write
        "platform :ios, '15.0'",                   // a line with no key
    ])
    func rejectsTextOutsideTheSubset(_ text: String) {
        #expect(PodfileLock.parse(text) == nil)
    }

    @Test func readsTheCocoaPodsVersion() throws {
        let lock = try #require(PodfileLock(try lockFile("pods-tiny")))
        #expect(lock.cocoaPodsVersion == "1.15.2")
    }

    @Test func aPodfileIsntALockFile() throws {
        #expect(PodfileLock(try lockFile("pods-invalid")) == nil)
    }

    @Test func yamlWithoutPodsIsntALockFile() {
        #expect(PodfileLock("name: CI\non: push\n") == nil)
    }
}
