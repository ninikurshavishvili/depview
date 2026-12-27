# Product requirements

depview shows the dependency graph of a Swift package or an Xcode app in the
terminal and answers *why is this package here?* The next goal is to read
**CocoaPods** projects too, and to tell a team **which pods can move to Swift
Package Manager today**, because CocoaPods' central registry stopped accepting
new pods and versions on **December 2, 2026**.

## Where depview is today (v1.1.0)

| Area | What exists |
| --- | --- |
| Commands | `tree` (default), `why <package>`, `stats`, `export` (Mermaid, DOT, JSON) |
| Inputs | A Swift package (via `swift package show-dependencies`); an `.xcodeproj`/`.xcworkspace` (pbxproj + `Package.resolved` + DerivedData manifests) |
| Smarts | Dominator tree (`+N`, "every path goes through"), branch/commit pins, licenses from license files, heaviest dependencies |
| Output | Colours with `NO_COLOR` support, JSON, exit codes 0/1/2/64, an error message **and a hint** for every error |
| Quality | Swift 6, Swift Testing, about 118 tests, snapshot fixtures, CI on Xcode 16.0 and latest |
| Distribution | Homebrew tap `ninikurshavishvili/tap/depview`, tags `v1.0.0`, `v1.1.0`, README with vhs recordings |
| Code map | `Sources/DepViewCore/{Loaders, Queries, Renderers}`, `Sources/depview` (commands), `Tests/DepViewCoreTests` |
| Promised in README | "CocoaPods: reading `Podfile.lock`, so projects moving from CocoaPods to SwiftPM can see both" |

## Why now

- CocoaPods trunk became read-only on December 2, 2026. Existing pods still
  install, but no pod can publish a fix or a new version there again.
- Big SDKs (Firebase, Google Mobile Ads and others) now ship new versions only
  through SwiftPM or manual downloads.
- Teams with a `Podfile` must answer one question: *what blocks us from
  switching?* No tool answers it from the project itself. depview already
  understands graphs, pins and "why"; this is its natural next step.

## Goal

1. **See both:** `tree`, `why`, `stats` and `export` show pods and Swift
   packages in one graph (v1.2.0).
2. **Plan the move:** `depview migrate` prints, for every pod, whether a Swift
   package is ready, partly ready, missing, local, or abandoned, with links and
   a next step (offline in v1.3.0, with online checks in v1.4.0).
3. **Share what we learn:** run it on a fixed list of open-source iOS apps,
   publish the method and results, and contribute Swift package support to the
   most-needed pods that lack it.

## Users

| Persona | Needs |
| --- | --- |
| iOS lead with a CocoaPods app | A list of blockers to plan the migration sprint |
| Developer doing the migration | For each pod: the Swift package URL, product name, version to pick |
| Open-source maintainer | To know which popular pods still need a `Package.swift` |
| CI owner | A check that fails when a new pod without SwiftPM support is added |

## Non-goals

- Editing the `Podfile`, the Xcode project or `Package.swift`. depview reads;
  it never changes a project.
- A Mac app, for now. The page from `depview open` comes first; an app can reuse
  the same core later, and needs a paid Apple developer account to ship.
- Running `pod install` or needing CocoaPods (Ruby) installed.
- Carthage support (may come later as its own milestone).
- Guessing. Anything depview can't confirm is reported as **unknown**.

## Functional requirements

| ID | Requirement | Story |
| --- | --- | --- |
| FR-01 | Read `Podfile.lock` without Ruby or CocoaPods installed: `PODS`, `DEPENDENCIES`, `SPEC REPOS`, `EXTERNAL SOURCES`, `CHECKOUT OPTIONS`, `COCOAPODS`. Handle quoted entries (`- "GoogleUtilities/Environment (7.12.0)"`). | US-01 |
| FR-02 | Turn pods into `DependencyNode`s: name, version, children, and pin: release (trunk), branch or commit (`:git` + `CHECKOUT OPTIONS`), local (`:path`). | US-01 |
| FR-03 | Group subspecs under their pod (`Firebase/Analytics` → `Firebase`) by default; `--subspecs` shows them separately. | US-01 |
| FR-04 | The project's direct pods come from `DEPENDENCIES`; the graph root is the app. | US-01 |
| FR-05 | Find `Podfile.lock` next to the `.xcworkspace`/`.xcodeproj`, or take it as the path argument. | US-02 |
| FR-06 | When a project has both pods and Swift packages, show one graph; every node says where it comes from (`pod` or `spm`). | US-02 |
| FR-07 | `why`, `stats` and `export` work on pods exactly as on Swift packages. JSON gains a `source` field. | US-03 |
| FR-08 | Licenses for pods come from `Pods/<Name>/LICENSE*` when the `Pods` folder exists; otherwise unknown. | US-03 |
| FR-09 | `depview migrate` classifies every pod: **Ready**, **Partial**, **No SwiftPM**, **Local**, **Abandoned**, **Unknown** (definitions below). | US-05 |
| FR-10 | For Ready/Partial pods, show the package URL, the product name(s) and the first release that supports SwiftPM when known. | US-05 |
| FR-11 | A curated mapping file (`pod-spm-map.json`) covers pods whose Swift package lives elsewhere or has another name. Every entry has a source link. | US-04 |
| FR-12 | Online checks (podspec source URL, `Package.swift` in the repository, release tags, archived/last push) run only when allowed; `--offline` uses only the lock file, the mapping file and the cache. | US-06 |
| FR-13 | Use `GITHUB_TOKEN` when set; respect rate limits; never crash on network errors (that pod becomes Unknown with a reason). | US-06 |
| FR-14 | Output formats: text (default), `--markdown` (for an issue or PR), `--json`. | US-05 |
| FR-15 | `--fail-on <status>` exits 1 when any pod has that status, for CI. | US-07 |
| FR-16 | A reproducible survey script runs `migrate --json` on a pinned list of open-source repositories and writes a results table. | US-08 |
| FR-17 | Upstream pull requests that add Swift package support are tracked with link and status in `docs/survey/contributions.md`. | US-09 |
| FR-18 | A Ready pod that a pod staying in CocoaPods depends on **waits** for that pod: `migrate` doesn't count it as able to move now, and names what it waits for. | US-10 |
| FR-19 | `migrate --plan` prints the order to move in: which pods must move together because they share a dependency, then which blockers hold back the most pods. | US-11 |
| FR-20 | When `swift` takes longer than two seconds, depview says on stderr what it's waiting for. | US-12 |
| FR-21 | Reading a Swift package leaves its folder as it was: no new `.build`, and no new or changed `Package.resolved`. | US-12 |
| FR-22 | `depview open` writes the graph as one HTML file that works without a network, and opens it in the browser. | US-13 |
| FR-23 | The page answers: what uses this package, what goes away with it if it's removed, which dependencies bring in the most, and which pods can move. | US-13, US-14 |

### Migration statuses

| Status | Meaning | Next step depview prints |
| --- | --- | --- |
| **Ready** | The pod's repository has `Package.swift` in a release at or after the pod's locked version, or the mapping file names a released Swift package, or the pod only comes in through Ready pods | "Add <url>, product <name>, from <version>", or nothing to add when it comes with another pod |
| **Partial** | SwiftPM support exists but only on a branch, in a version newer than a major bump, or without every subspec; or the pod only comes in through pods that are Partial | What is missing |
| **No SwiftPM** | Repository found, no `Package.swift`, no mapping entry | "Ask upstream, use a fork, or replace" + link to issues |
| **Local** | `:path` pod in your own repository | "Add a Package.swift to <path>" |
| **Abandoned** | Repository archived, or no push for 24 months, and no SwiftPM | "Replace it" |
| **Unknown** | depview couldn't confirm (offline, rate limit, private spec repository, a source that isn't on GitHub, no library it can read) | The reason, and how to find out |

## Non-functional requirements

| ID | Requirement |
| --- | --- |
| NFR-01 | No new third-party dependencies unless a story justifies one. The Podfile.lock reader is a small, tested parser for the subset CocoaPods writes. |
| NFR-02 | Offline by default for `tree`/`why`/`stats`/`export`/`open`. Only `migrate` uses the network itself, and says so. For a Swift package, `swift package show-dependencies` downloads packages it doesn't have yet; depview says so too (`FR-20`). |
| NFR-03 | Deterministic output: same input → byte-identical output (sorted), so snapshot tests and CI diffs work. |
| NFR-04 | Network results are cached (`~/Library/Caches/depview`) for 24 hours; `--refresh` ignores the cache. |
| NFR-05 | Builds with Xcode 16.0 (swift-tools-version 6.0) for Homebrew users, macOS 13+. |
| NFR-06 | Never sends project contents anywhere. Only public names (pod name, repository URL) go to public endpoints; a pod from a private spec repository isn't looked up. |
| NFR-07 | A medium project (about 60 pods) reports in under 10 s online with a warm cache, under 1 s offline. |
| NFR-08 | The page from `depview open` loads nothing from the network, sends nothing, and contains no path from this Mac, so it's safe to share with a teammate. |

## Open questions

- ~~Exact CDN layout for podspec JSON~~ Confirmed in `T-17` (December 2026):
  the shard is the first three hex digits of the MD5 of the pod name, e.g.
  `d/a/2` for Alamofire. `cdn.cocoapods.org/all_pods_versions_d_a_2.txt` lists
  each pod in that shard with its versions, `/`-separated, and
  `cdn.cocoapods.org/Specs/d/a/2/Alamofire/5.8.1/Alamofire.podspec.json` is a
  podspec. Podspecs answer with a 301 to `cdn.jsdelivr.net/cocoa/Specs/…`, so
  the HTTP client must follow redirects.
- How to treat binary-only pods (`.xcframework` in a zip) that have a
  `binaryTarget` Swift package elsewhere: likely **Partial** with a note.
- Survey list: which open-source apps still commit a `Podfile.lock`
  (`T-28`). Pin each to a commit SHA so the results can be reproduced.
