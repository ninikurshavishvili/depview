# Engineering guidelines

How depview is built and changed. These rules match the code as of v1.1.0;
follow the existing patterns before inventing new ones.

## Architecture

```text
Sources/
├── DepViewCore/                 Library: everything testable
│   ├── Graph.swift              DependencyNode, DependencyGraph, Pin
│   ├── DepViewError.swift       Every error: message, hint, exit code
│   ├── Loaders/                 Inputs → DependencyGraph
│   │   ├── GraphLoader.swift    protocol GraphLoader
│   │   ├── ProjectDetector.swift
│   │   ├── SPMLoader.swift, XcodeLoader.swift, Xcode/…
│   │   └── Pods/                NEW (M1): PodfileLock.swift, PodsLoader.swift
│   ├── Queries/                 Graph → answers (Dominators, WhyQuery, GraphStats; NEW (M10): PageModel)
│   │   └── Migration/           NEW (M3): MigrationStatus, MigrationAdvisor, MappingTable
│   ├── Network/                 NEW (M4): HTTPClient, Fetcher, PodspecSource, GitHubChecks, OnlineChecks, FactsCache
│   ├── Renderers/               Answers → text/JSON/Mermaid/DOT (+ MigrationRenderer; NEW (M10): HTMLRenderer)
│   └── Resources/               NEW (M3): pod-spm-map.json, (M10) page.html, compiled in with resources: [.embedInCode(…)]
└── depview/                     ArgumentParser commands only: thin
Tests/DepViewCoreTests/          Swift Testing + Fixtures/ snapshots
```

| Layer | Owns | Must not |
| --- | --- | --- |
| Loaders | Reading files and tools into a `DependencyGraph` | Print anything; know about colours |
| Queries | Pure functions over graphs and facts | Touch disk or network |
| Network | Fetching facts behind protocols, caching | Decide statuses (that's `MigrationAdvisor`) |
| Renderers | Turning results into text/JSON | Compute graph facts |
| Commands | Parsing options, wiring, exit codes | Contain logic worth testing |

## Rules for the CocoaPods work

- **No Ruby, no CocoaPods gem, no YAML library.** `PodfileLock` parses the
  subset CocoaPods writes. Keep it small, with a fixture per shape it handles.
- **`MigrationAdvisor` is pure.** Input: lock file graph, mapping table, and a
  dictionary of *facts* per pod (repository URL, `hasPackageSwift`, tags,
  archived, lastPush). Output: report. All status logic is tested without a
  network.
- **Network behind a protocol.** `HTTPClient` has a `URLSession` version and a
  fake for tests. Tests never touch the network.
- **Only public data leaves the machine** (`NFR-06`): pod names and public
  repository URLs. Never file contents.
- **Rate limits are normal, not errors.** A 403/429 from GitHub marks the
  remaining pods Unknown with a hint about `GITHUB_TOKEN`.
- **Spend few API requests.** GitHub's API allows 60 an hour without a token, so
  depview asks it only whether a repository without a Swift package is archived
  or inactive. Tags come from git's own `info/refs` address, and `Package.swift`
  from `raw.githubusercontent.com`; neither counts.
- **The token goes only to `api.github.com`**, and never along with a redirect to
  another server.
- **Mapping entries need proof.** Every `pod-spm-map.json` entry has a
  `sourceLink` to the repository or docs that show the Swift package. A test
  enforces it. Never add an entry from memory.
- **The mapping table is compiled in.** `pod-spm-map.json` is a resource with
  `.embedInCode`, not `.copy`: the Homebrew formula installs only the
  `depview` binary, so a resource bundle next to it wouldn't be there.

## Swift conventions

- Swift 6 language mode, `swift-tools-version: 6.0` (Xcode 16.0 must still
  build it, for Homebrew users). macOS 13+.
- Value types; `Sendable` everywhere public. No force unwraps outside tests.
- Doc comments on public API say what and why, in the plain voice of the
  existing code.
- New error cases go in `DepViewError` with message, hint and exit code.

## Testing

- Swift Testing (`@Test`, `#expect`, `#require`), as in the existing tests.
- Fixtures in `Tests/DepViewCoreTests/Fixtures`. Snapshot files: delete one
  and run `swift test` to regenerate it, then review the diff.
- One fixture per Podfile.lock shape (tiny, subspecs, external, quoted,
  invalid, large real-world sample with a compatible licence).
- Never call a mutating method inside `#expect`; bind the result first.
- Bug fixes start with a failing test.
- CI (`.github/workflows/ci.yml`) runs `swift build` and `swift test` on
  Xcode 16.0 and the latest Xcode. Red CI blocks merging.

## Git, pull requests and releases

- Branch per milestone: `feat/pods-loader`, `feat/pods-graph`,
  `feat/migrate-offline`, `feat/migrate-online`, `release/v1.3.0`,
  `docs/survey`.
- Milestones built at the same time each get their own worktree and change only
  the files their plan gives them, as in [PLAN_1_5_0.md](PLAN_1_5_0.md).
- Pull request per milestone, merged with **Rebase and merge** so every commit
  lands on `main`. See [AUTOMATED_COMMITS.md](AUTOMATED_COMMITS.md).
- Update `CHANGELOG.md` (Unreleased) and the story status in
  [USER_STORIES.md](USER_STORIES.md) in the same PR.

### Release checklist

1. Bump `version:` in `Sources/depview/DepView.swift`.
2. Move CHANGELOG Unreleased under the new version.
3. Re-record changed vhs tapes; update README.
4. Merge, then tag `vX.Y.Z` on `main` and create a GitHub release with notes.
5. Update `Formula/depview.rb` in `ninikurshavishvili/homebrew-tap`: `url` to the new tag tarball, new `sha256`. Run `brew install --build-from-source` and `brew test` locally.

## Definition of Done

- [ ] Acceptance criteria pass, by test or recorded manual check
- [ ] CI green on both Xcode versions
- [ ] CLI design checklist passes for any output change
- [ ] Docs, story status and CHANGELOG updated
- [ ] Merged through a reviewed PR with Rebase and merge
