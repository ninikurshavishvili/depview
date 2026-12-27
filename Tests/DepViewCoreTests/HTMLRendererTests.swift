import CryptoKit
import Foundation
import Testing
@testable import DepViewCore

struct HTMLRendererTests {
    private func page(_ graph: DependencyGraph) throws -> String { try HTMLRenderer().render(PageModel(graph: graph)) }

    /// What's between `open` and the next `close` in the page.
    private func content(of html: String, from open: String, to close: String) throws -> String {
        let start = try #require(html.range(of: open))
        let end = try #require(html.range(of: close, range: start.upperBound..<html.endIndex))
        return String(html[start.upperBound..<end.lowerBound])
    }

    private func data(in html: String) throws -> String {
        try content(of: html, from: #"<script type="application/json" id="data">"#, to: "</script>")
    }

    // The page's own part is code, so only the data has a snapshot.
    @Test func dataForAPackage() throws {
        let model = PageModel(graph: try SPMLoader.parse(fixture("spm-medium")))
        try expectSnapshot(String(decoding: try JSONEncoder.depview.encode(model), as: UTF8.self), named: "spm-medium.page.json")
    }

    @Test func holdsTheModel() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let html = try page(graph)
        let decoded = try JSONSerialization.jsonObject(with: Data(try data(in: html).utf8)) as? NSDictionary
        let model = try JSONSerialization.jsonObject(with: JSONEncoder.depview.encode(PageModel(graph: graph))) as? NSDictionary
        #expect(decoded == model)
        #expect(html.contains("<title>Medium · depview</title>"))
        #expect(!html.contains("{{"))
    }

    // US-13/AC3: nothing from outside, and a policy that blocks it.
    @Test func loadsNothingFromOutside() throws {
        let html = try page(makeGraph(root: "app", edges: ["app": []]))
        for loader in ["src=", "<link", "<img", "<iframe", "@import", "url(", "fetch(", "XMLHttpRequest", "import(", "innerHTML"] {
            #expect(!html.contains(loader), "\(loader)")
        }
        // The only address is the name of the SVG format, which nothing opens.
        let addresses = Set(html.matches(of: #/https?://[\w./]+/#).map { String($0.output) })
        #expect(addresses == ["http://www.w3.org/2000/svg"])
    }

    // The policy names the page's own style and script by hash: a changed one wouldn't run.
    @Test func thePolicyAllowsOnlyThePagesOwnScript() throws {
        let html = try page(makeGraph(root: "app", edges: ["app": []]))
        func hash(_ element: String) throws -> String {
            let text = try content(of: html, from: "<\(element)>", to: "</\(element)>")
            return "'sha256-\(Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString())'"
        }
        #expect(try content(of: html, from: #"http-equiv="Content-Security-Policy" content=""#, to: "\"")
                == "default-src 'none'; style-src \(hash("style")); script-src \(hash("script")); base-uri 'none'; form-action 'none'")
        #expect(html.components(separatedBy: "<style>").count == 2)
        #expect(html.components(separatedBy: "<script>").count == 2)
        #expect(!html.contains(" style=\""))
    }

    // US-13/AC7
    @Test(arguments: ["</script><b>", "<!--<script>", "\"><img onerror=alert(1)>", "a & b", "{{data}}", "\u{2028}\\\""])
    func aNameIsOnlyText(name: String) throws {
        var graph = makeGraph(root: "app", edges: ["app": ["evil"], "evil": []])
        graph.nodes["evil"] = DependencyNode(id: "evil", name: name, version: nil, url: nil, children: [])
        graph.nodes["app"] = DependencyNode(id: "app", name: name, version: nil, url: nil, children: ["evil"])
        let html = try page(graph)
        let clean = try page(makeGraph(root: "app", edges: ["app": []]))
        // As many tags as a page with harmless names, and none in the data.
        #expect(html.components(separatedBy: "<").count == clean.components(separatedBy: "<").count)
        let json = try data(in: html)
        #expect(!json.contains("<") && !json.contains(">"))
        let decoded = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        #expect(decoded?["project"] as? String == name)
    }

    // US-13/AC8, NFR-03
    @Test func isByteIdenticalOnTwoRuns() throws {
        let graph = try SPMLoader.parse(fixture("spm-medium"))
        let first = try page(graph)
        for _ in 0..<5 { #expect(try page(graph) == first) }
    }
}
