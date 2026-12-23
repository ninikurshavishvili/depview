# User stories and milestones

Each milestone is one pull request (M4 may be two). Stories trace to
[PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md). Acceptance criteria use
*Given / When / Then*; every criterion the core can express gets a Swift
Testing test, named in the task.

## Roadmap

| Milestone | Outcome | Stories | Release | Status |
| --- | --- | --- | --- | --- |
| M0 | Docs and `CLAUDE.md` in the repo | — | — | Done |
| M1 | depview reads `Podfile.lock` into a graph | US-01 | — | Done |
| M2 | Pods and Swift packages in one `tree`/`why`/`stats`/`export` | US-02, US-03 | **v1.2.0** | Done |
| M3 | `depview migrate`, offline: mapping table and report | US-04, US-05 | — | Done |
| M4 | Online checks, cache, CI gate | US-06, US-07 | **v1.4.0** | In progress |
| M5 | Release: README, recording, Homebrew | — | **v1.3.0** | Done |
| M6 | Survey of open-source apps, write-up, LinkedIn post | US-08 | — | Backlog |
| M7 | Swift package support contributed to pods that need it | US-09 | — | Backlog |

M5 ships before M4: `migrate` is useful offline, and the README already explains
it, so people get it in v1.3.0. The online checks follow in v1.4.0.

---

## M0 — Setup

| Task | Description | Status |
| --- | --- | --- |
| T-01 | Add `docs/` (these files) and root `CLAUDE.md` | Done |
| T-02 | Make sure every future commit uses the noreply email (see AUTOMATED_COMMITS.md §3) | Done |
| T-03 | Add `CHANGELOG.md` with an Unreleased section (none exists yet) | Done |

## M1 — Read Podfile.lock

### US-01 Read a CocoaPods lock file

**As an** iOS developer with a CocoaPods app, **I want** depview to understand
my `Podfile.lock`, **so that** I see my pods as a dependency graph.

Requirements: `FR-01`–`FR-04`, `NFR-01`, `NFR-03`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A lock file with `Alamofire (5.8.1)` in `PODS` and in `DEPENDENCIES` | It is parsed | A node `Alamofire`, version `5.8.1`, pin release, child of the root |
| AC2 | `Firebase/Analytics` and `Firebase/Core` subspecs | Parsed with default options | One node `Firebase`; its children are the union of the subspecs' external dependencies |
| AC3 | Same file | Parsed with subspecs on | Separate `Firebase/Analytics` and `Firebase/Core` nodes |
| AC4 | `MyLib` with `:path: "../MyLib"` | Parsed | `MyLib` is local (`isLocal`), no pin |
| AC5 | `Foo` with `:git:` + `:branch: main` and a `CHECKOUT OPTIONS` commit | Parsed | Pin `branch`, version `main`; the commit is kept for display |
| AC6 | Quoted entries (`- "GoogleUtilities/Environment (7.12.0)"`) | Parsed | Same result as unquoted |
| AC7 | A file that isn't a lock file | Parsed | `DepViewError.unreadablePodfileLock(path:)` with a hint |
| AC8 | The same file twice | Parsed | Identical graphs (deterministic order) |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-04 | Fixtures: `pods-tiny.lock`, `pods-firebase.lock` (subspecs), `pods-external.lock` (path, git branch, git commit), `pods-quoted.lock`, `pods-invalid.lock` | — | Done |
| T-05 | `PodfileLock` reader for the YAML subset CocoaPods writes (top-level keys, `- item` lists, nested `- dep` lists, `key: value` maps) | `PodfileLockTests` | Done |
| T-06 | `PodsLoader: GraphLoader` → `DependencyGraph` (root = project name) | `PodsLoaderTests` AC1, AC4, AC5, AC8 | Done |
| T-07 | Subspec grouping and `--subspecs` option in the core | AC2, AC3 | Done |
| T-08 | New error case with message, hint and exit code 1 | `ErrorTests`, `PodsLoaderTests` AC7 | Done |

## M2 — One graph for pods and packages (v1.2.0)

### US-02 See pods and Swift packages together

**As a** developer mid-migration, **I want** one tree with both pods and Swift
packages, **so that** I see the whole app.

Requirements: `FR-05`, `FR-06`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A folder with `App.xcworkspace` and `Podfile.lock` | `depview tree` | Pods and Swift packages appear under the app |
| AC2 | Same | — | Pods are marked as pods (colour `D-06` and a `pod` tag in JSON) |
| AC3 | A path straight to `Podfile.lock` | `depview tree Podfile.lock` | Only pods are shown |
| AC4 | A CocoaPods project whose Xcode packages aren't resolved | `depview tree` | Pods show; the existing DerivedData warning still appears for packages |

### US-03 why, stats and export understand pods

Requirements: `FR-07`, `FR-08`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A pod reached through two other pods | `depview why <pod>` | Same answer format as for packages |
| AC2 | A `Pods` folder with license files | `depview stats` | Pod licenses are counted; summary shows `N pods, M packages` |
| AC3 | Any combined project | `depview export --format json` | Each package has `"source": "pod"` or `"spm"` |
| AC4 | Existing SPM-only fixtures | All snapshot tests | Unchanged output (no regressions) |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-09 | `DependencyNode.source` (`.spm`, `.cocoapods`), defaulting to `.spm` | Existing tests pass unchanged | Done |
| T-10 | `ProjectDetector`: find `Podfile.lock`; accept it as the argument | `ProjectDetectorTests` | Done |
| T-11 | Merge pods into the Xcode graph under the app root | `XcodeLoaderTests` + new combined fixture | Done |
| T-12 | Renderers: pod colour/tag in tree, `source` in JSON, counts in stats | Snapshot fixtures | Done |
| T-13 | Pod licenses from `Pods/<Name>/` | `PodsLoaderTests`, `GraphStatsTests` (reads with `LicenseFile`, covered by `LicenseFileTests`) | Done |
| T-14 | Release v1.2.0: version string, README "CocoaPods" section, CHANGELOG, tag, Homebrew formula | Manual | Done |

## M3 — Migration report, offline

### US-04 A curated map of pods to Swift packages

**As a** maintainer of depview, **I want** a reviewed table of pods whose Swift
package lives at another URL or under another name, **so that** common pods are
classified correctly without network calls.

Requirements: `FR-11`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | The mapping file | Loaded | Every entry has `pod`, `packageURL`, `products`, `sourceLink` (proof) and optional `minVersion`, `notes` |
| AC2 | An entry without `sourceLink` | Tests run | A test fails |
| AC3 | A subspec pod (`Firebase/Analytics`) | Looked up | Maps to the package product for that subspec when listed |
| AC4 | A pod used through subspecs the Podfile lists (`Firebase/Crashlytics`) | Looked up | Only those subspecs count; subspecs they pull in (`Firebase/CoreOnly`) don't. For a pod the Podfile doesn't list, the subspecs other pods list count |

### US-05 Migration report

**As an** iOS lead, **I want** `depview migrate` to tell me, per pod, whether I
can switch to SwiftPM, **so that** I can plan the migration.

Requirements: `FR-09`, `FR-10`, `FR-14`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A lock file, `--offline` | `depview migrate --offline` | Every pod gets a status; mapped pods are Ready/Partial; others are Local or Unknown |
| AC2 | Any report | Text output | Grouped by status, worst first; each line has a next step (`D-09`) |
| AC3 | `--markdown` | — | A table ready to paste into an issue |
| AC4 | `--json` | — | Stable schema: `pod`, `version`, `status`, `reason`, `packageURL`, `products`, `nextStep` |
| AC5 | Only Ready pods | Summary line | "All N pods can move to Swift Package Manager." |
| AC6 | A pod the Podfile doesn't list, brought in only by Ready or Partial pods | `depview migrate` | It takes their status, says "comes with" the pods that bring it in, and has nothing to add |
| AC7 | A pod whose name and version take more than 28 columns | Text output | It gets a line of its own, and every pod's details stay in the same column (`D-11`) |
| AC8 | Three or more Unknown pods with the same reason and next step | Text output | One block: their names, then the reason and next step once. Markdown and JSON keep one row per pod |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-15 | `Resources/pod-spm-map.json` schema + loader | `MappingTableTests` AC1–AC3, `PodVersionTests` | Done |
| T-16 | `MigrationStatus` + `MigrationAdvisor` (pure: lock file + mapping + facts → report) | `MigrationAdvisorTests` per status, `MigrationStatusTests` | Done |
| T-17 | Seed the mapping table with 20–30 widely used pods, **each verified** against the pod's repository with a link. Confirm the CocoaPods CDN layout for podspec JSON at the same time. | AC2 test, `MappingTableTests` on the bundled table | Done |
| T-18 | `MigrationRenderer`: text, markdown, JSON | Snapshot fixtures, `MigrationRendererTests` | Done |
| T-19 | `migrate` command with `--offline`, `--markdown`, `--json` | `MigrateCommandTests` (runs the built binary), `ProjectDetectorTests` | Done |

## M4 — Online checks and CI gate

### US-06 Check each pod's repository

**As an** iOS lead, **I want** depview to look up pods that aren't in the
mapping table, **so that** the report covers every pod.

Requirements: `FR-12`, `FR-13`, `NFR-04`, `NFR-06`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A trunk pod not in the map | `depview migrate` | depview finds its source repository from its podspec and checks for `Package.swift` at the release tag for the locked version or later |
| AC2 | Repository is archived, or no push in 24 months, and no SwiftPM | — | Abandoned |
| AC3 | No network | — | Those pods are Unknown with reason "offline"; exit code 0 |
| AC4 | GitHub rate limit hit | — | Remaining pods Unknown; hint: set `GITHUB_TOKEN` |
| AC5 | A second run within 24 h | — | Served from cache; `--refresh` bypasses it |
| AC6 | Any run | — | Only pod names and public repository URLs leave the machine |
| AC7 | A pod from a private spec repository, or from a `:podspec` or `:http` source | `depview migrate` | Not looked up; Unknown, and the reason says so. When the lock file doesn't say which spec repository a pod is from, depview first looks for it in the CDN's public list, which only takes three digits of a hash, not the name |
| AC8 | A `Package.swift` for a tools version before 4.0, or none given | — | It doesn't count: SwiftPM no longer opens it |
| AC9 | A repository with a Swift package | — | The report names a product only when it's clear from `Package.swift`: the one named like the pod or its subspec, or the only library of a package without plugins. Otherwise it lists the products to choose from. No library depview can read: Unknown |
| AC10 | A podspec that points to a download, or to a repository that isn't on GitHub | — | Unknown, and the reason says which. A download from a GitHub release counts as that repository |

### US-07 Fail CI on new blockers

Requirements: `FR-15`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A pod with status No SwiftPM | `depview migrate --fail-on no-swiftpm` | Exit code 1, report printed |
| AC2 | No such pod | Same | Exit code 0 |
| AC3 | `--fail-on` given more than once | — | Exit code 1 when a pod has any of those statuses |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-20 | `HTTPClient` protocol; URLSession implementation; fake for tests | `FetcherTests` | Done |
| T-21 | Podspec source lookup (local `~/.cocoapods/repos` first, then CDN) | `PodspecSourceTests` AC1, AC7, AC10 | Done |
| T-22 | GitHub checks: `Package.swift` at tag, tags list, archived, last push; `GITHUB_TOKEN` | `GitHubChecksTests` AC1, AC2, AC4, AC8; `OnlineChecksTests` AC3, AC10; `MigrationAdvisorTests` AC9 | Done |
| T-23 | Disk cache with 24 h expiry, `--refresh` | `CacheTests` AC5 | Done |
| T-24 | `--fail-on` with exit codes, and a CI example in the README | `MigrateCommandTests` | Done |

## M5 — Release v1.3.0

| Task | Description | Status |
| --- | --- | --- |
| T-25 | README: CocoaPods and `migrate` in the opening, status table (the CI example needs `--fail-on`, so it moves to M4) | Done |
| T-26 | `Assets/tapes/migrate.tape` recording on a real open-source CocoaPods app; screenshot | Done |
| T-27 | CHANGELOG, version string, tag `v1.3.0`, Homebrew formula update | Done |

## M6 — Survey and write-up

### US-08 How ready is open-source iOS for SwiftPM?

**As a** reader on LinkedIn or the Swift forums, **I want** real numbers on
CocoaPods dependencies after the freeze, **so that** I can judge my own
project.

Requirements: `FR-16`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | `Scripts/survey/repos.txt` with 30–50 public iOS apps that commit a `Podfile.lock`, each pinned to a commit SHA | `Scripts/survey/run.sh` | `docs/survey/2026-12-cocoapods.md` and `results.json` are written |
| AC2 | The write-up | — | States method, date, list, limitations, and that numbers are for this sample only |
| AC3 | The LinkedIn post draft | — | ≤ 1,300 characters, one chart or table, link to the write-up and the tool; no claims beyond the data |

| Task | Description | Status |
| --- | --- | --- |
| T-28 | Choose the repository list (public, maintained, `Podfile.lock` committed), pin SHAs | Backlog |
| T-29 | Survey script and results write-up | Backlog |
| T-30 | LinkedIn post draft in `docs/survey/linkedin-post.md` | Backlog |

## M7 — Contribute upstream

### US-09 Help the pods that block the most apps

**As an** open-source contributor, **I want** to add Swift package support to
the most-needed pods without it, **so that** many apps can finish migrating.

Requirements: `FR-17`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | The survey's top "No SwiftPM" pods that are still maintained | Before any PR | Existing issues and PRs about SwiftPM are read; if one exists, help there instead |
| AC2 | A chosen pod | PR opened | Adds `Package.swift`, builds in CI, follows the project's contributing guide, explains how it was tested |
| AC3 | Each PR | — | Tracked in `docs/survey/contributions.md` with link and status |

| Task | Description | Status |
| --- | --- | --- |
| T-31 | Pick 3 pods; read their issues and contributing guides | Backlog |
| T-32 | One quality PR per pod; follow up on review | Backlog |
