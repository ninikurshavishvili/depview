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
| M4 | Online checks, cache, CI gate | US-06, US-07 | **v1.4.0** | Done |
| M5 | Release: README, recording, Homebrew | — | **v1.3.0** | Done |
| M6 | Survey of open-source apps, write-up, LinkedIn post | US-08 | — | Backlog |
| M7 | Swift package support contributed to pods that need it | US-09 | — | Backlog |
| M8 | `migrate` tells what moves now and what waits; `--plan` | US-10, US-11 | — | Done |
| M9 | Slow runs say what they're doing and leave no files | US-12 | — | Done |
| M10 | `depview open`: the graph as an interactive page | US-13, US-14 | — | Done |
| M11 | Join the three and release | — | **v1.5.0** | In progress |

M5 ships before M4: `migrate` is useful offline, and the README already explains
it, so people get it in v1.3.0. The online checks follow in v1.4.0.

M8, M9 and M10 are built at the same time, in three chats, and ship before M6:
the survey needs M8's numbers. [PLAN_1_5_0.md](PLAN_1_5_0.md) says which files
each may change.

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
| AC9 | `MyLib` with `:path: "/Users/name/Work/MyLib"`, or `"~/Work/MyLib"` | Parsed | That folder, not one inside the project |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-04 | Fixtures: `pods-tiny.lock`, `pods-firebase.lock` (subspecs), `pods-external.lock` (path, git branch, git commit), `pods-quoted.lock`, `pods-invalid.lock` | — | Done |
| T-05 | `PodfileLock` reader for the YAML subset CocoaPods writes (top-level keys, `- item` lists, nested `- dep` lists, `key: value` maps) | `PodfileLockTests` | Done |
| T-06 | `PodsLoader: GraphLoader` → `DependencyGraph` (root = project name) | `PodsLoaderTests` AC1, AC4, AC5, AC8, AC9 | Done |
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
| T-28 | Choose the repository list (public, maintained, `Podfile.lock` committed), pin SHAs | Done |
| T-29 | Survey script and results write-up | In progress: the script is done, the results wait for v1.5.0 |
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

## M8 — Migration order

### US-10 Know which pods can really move now

**As a** developer doing the migration, **I want** depview to tell me when a
pod with a Swift package has to wait for another pod, **so that** I don't add
the package and end up with the library in the app twice.

Requirements: `FR-18`

Today's report counts a pod as able to move when it has a Swift package, even
if a pod that stays in CocoaPods still brings it in. Found on real apps on
2026-12-27, with depview 1.4.0:

| App | "Can move now" in 1.4.0 | Can move now | Waiting |
| --- | --- | --- | --- |
| VLC for iOS | 11 of 15 | 10 | 1, for OneDriveSDK |
| ProteGO-Safe | 26 of 27 | 12 | 14, for Firebase |
| Element | 28 of 38 | 22 | 6, for MatrixSDK |

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | Ready pod B, and pod A that depends on it and isn't Ready | `depview migrate` | B waits for A: it isn't counted in "can move now", and its line says "waits for A" |
| AC2 | A depends on B, B on C; A isn't Ready, B and C are | — | B and C both wait for A. Only pods that aren't Ready are named, never B |
| AC3 | A Ready pod the Podfile lists, that a pod that isn't Ready also depends on | — | It waits too: its Podfile line can go, but the pod stays |
| AC4 | Any waiting pod | Text and Markdown | Waiting pods have their own group, `» Waiting (n)`, before Ready. The next step says what to solve first (`D-09`, `D-12`) |
| AC5 | Some pods wait | Summary line | "10 of 15 pods can move to Swift Package Manager now. 1 more waits for OneDriveSDK." With several blockers: "14 more wait for other pods." |
| AC6 | Any report | `--json` | Each pod has `waitsFor`, a sorted list, empty when nothing holds it back. `status` stays `ready` (`D-07`) |
| AC7 | A waiting pod | `--fail-on` with any status | Same exit code as in 1.4.0 |
| AC8 | A pod cycle | — | The report ends, and is the same on every run |

### US-11 Know what to move first

**As an** iOS lead, **I want** an order for the migration, **so that** I can
split it into pull requests that each leave the app working.

Requirements: `FR-19`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | Two pods that can move and share a dependency | `depview migrate --plan` | They're one step, "Move together", with the reason: the pod they share |
| AC2 | Pods that share nothing | — | A step each, smallest first, then by name |
| AC3 | Blockers | After the steps | "Then solve": each pod that isn't Ready, the ones that hold back the most pods first, with how many and its next step |
| AC4 | A pod that comes with another | — | Not a step of its own; the step says what it brings along |
| AC5 | Nothing can move | — | Says so, then the blockers |
| AC6 | `--plan` with `--json` or `--markdown` | — | Markdown prints the steps as a checklist. With `--json`, a usage error (exit code 64) with a hint: the JSON already has `waitsFor` |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-33 | `waitsFor` in `MigrationAdvisor` and `MigrationItem` | `MigrationAdvisorTests` US-10/AC1–AC3, AC8 | Done |
| T-34 | Waiting group, summary line, Markdown and JSON | `MigrationRendererTests`, `MigrateCommandTests` US-10/AC4–AC7 | Done |
| T-35 | `MigrationPlan`: steps and blockers, pure, from the report and the graph | New `MigrationPlanTests` US-11/AC1–AC5 | Done |
| T-36 | `--plan`, in text and Markdown | `MigrateCommandTests` US-11/AC6 | Done |
| T-37 | Mapping entries for the Firebase subspecs depview doesn't cover yet, like `Firebase/Functions` and `Firebase/Performance`, each with a `sourceLink` that was opened | `MappingTableTests` | Done |
| T-38 | README "migrate" text. Not the screenshot: M11 records it | — | Done |

## M9 — Progress on slow runs

### US-12 A slow run doesn't look frozen

**As a** developer trying depview for the first time, **I want** to see what it
is waiting for, **so that** I don't think it's stuck and stop it.

Requirements: `FR-20`, `FR-21`

On 2026-12-27, `depview stats` on the Firefox for iOS repository printed nothing
for three minutes while SwiftPM downloaded packages, and left a `.build` folder.

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | `swift` is done within two seconds | Any command | Nothing extra is printed |
| AC2 | `swift` takes longer | Any command that reads the project | One dim line on stderr: "Swift is reading MyApp's packages.", or, once SwiftPM downloads one, "Swift is downloading MyApp's packages. The first run can take a few minutes." |
| AC3 | stderr is a terminal | While waiting | The line also shows the seconds passed and the package being fetched, updates in place, and is cleared before the answer |
| AC4 | stderr isn't a terminal, or `NO_COLOR` is set | While waiting | The line prints once, without control characters; if a download starts later, its line follows, once |
| AC5 | Any run | — | stdout is byte-identical to 1.4.0's |
| AC6 | A Swift package without `.build` | `depview tree` | No `.build` in it afterwards; depview keeps its copy in `~/Library/Caches/depview` and uses it again next time |
| AC7 | A Swift package that has `.build` | — | depview uses it, so nothing is downloaded again |
| AC8 | A Swift package with or without `Package.resolved` | — | Afterwards it's byte-identical, or still missing |
| AC9 | Ctrl-C while waiting | — | The terminal line is cleared and no `swift` process keeps running |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-39 | `LoadProgress`: when to print and what, with the clock and the output passed in | New `LoadProgressTests` AC1–AC4 | Done |
| T-40 | `SwiftCLI` reports the lines `swift` prints while it runs | `SPMLoaderTests`; AC9 in `SlowRunTests` | Done |
| T-41 | Show progress for Swift packages, and for the local packages of Xcode projects | AC5, `XcodeLoaderTests` | Done |
| T-42 | A scratch folder in the cache when the package has no `.build`; `Package.resolved` left alone | `SPMLoaderTests` AC6–AC8, without the network: a package whose dependency is a local folder | Done |
| T-43 | Check AC3 and AC9 by hand on a large project; README "How it works" | Manual, recorded in the pull request | Done |

## M10 — An interactive page

### US-13 See the graph and explore it

**As an** iOS developer, **I want** to open my app's dependencies as a picture I
can click, **so that** I understand them without reading a long tree.

Requirements: `FR-22`, `FR-23`, `NFR-02`, `NFR-03`, `NFR-08`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | Any project depview reads | `depview open` | It writes one HTML file, opens it in the default browser, and prints where the file is |
| AC2 | `--output graph.html` | — | It writes that file and doesn't open it |
| AC3 | The page, with the network off | Opened | It works fully: no outside scripts, fonts or images, and a content security policy that blocks them |
| AC4 | A package is chosen | Graph view | Every path to it from the app is highlighted, and the page says who uses it directly, as `why` does |
| AC5 | A project with more than 60 packages | Opened | It starts with the direct dependencies; choosing one shows what's below it. A search field finds any package |
| AC6 | Local packages or pods | The file is searched for the home folder's path | Not found (`NFR-08`) |
| AC7 | A package named `</script><b>` | Opened | Shown as text; nothing in a name can run |
| AC8 | The same project twice | — | Byte-identical files (`NFR-03`) |
| AC9 | Dark mode, keyboard only, or a screen reader | — | Everything is readable and reachable; colour is never the only signal (`D-04`) |

### US-14 Try a change before making it

**As a** developer cleaning up dependencies, **I want** to see what a removal or
a move would do, **so that** I choose the ones worth the work.

Requirements: `FR-23`

| AC | Given | When | Then |
| --- | --- | --- | --- |
| AC1 | A direct dependency is chosen | "Remove" view | The packages that go away with it are marked and counted; the count matches `+N` in `tree` |
| AC2 | A package other packages use | "Remove" view | It says which packages must stop using it first |
| AC3 | Any project | "Brings in" view | Direct dependencies as bars, by how many packages only they bring in, as in `stats` |
| AC4 | A project with pods | "Migration" view | Each pod's status and next step, from depview's list and answers from the last 24 hours. No network: pods not checked yet say "Run depview migrate" |
| AC5 | A project without pods | — | No "Migration" view |

| Task | Description | Tests | Status |
| --- | --- | --- | --- |
| T-44 | `Dominators`: the packages that are there only because of one, not just how many | `DominatorsTests` US-14/AC1 | Done |
| T-45 | `PageModel`: everything the page shows, computed in Swift; paths from this Mac left out | New `PageModelTests` US-13/AC4–AC6, US-14 | Done |
| T-46 | `HTMLRenderer` and `Resources/page.html`, compiled in with `.embedInCode` | New `HTMLRendererTests` US-13/AC3, AC7, AC8, snapshot | Done |
| T-47 | Page: graph, search, remove, brings in, migration | Manual on VLC and Eigen, recorded in the pull request | Done |
| T-48 | `depview open` with `--output`; error with hint when the browser doesn't open | New `OpenCommandTests` US-13/AC1, AC2; `ErrorTests` | Done |
| T-49 | README: "open" section and Features | — | Done |

## M11 — Join and release v1.5.0

| Task | Description | Status |
| --- | --- | --- |
| T-50 | The page shows waiting pods and what they wait for (`waitsFor`), with a test | Done |
| T-51 | Run all commands on VLC, Element, Eigen and a Swift package; compare `migrate`'s numbers with the page | Done |
| T-52 | Record `migrate.png` again and add an image of the page (`D-14`) | Done |
| T-53 | Sort the CHANGELOG, update the Roadmap and "Coming next", version string | Done |
| T-54 | Tag `v1.5.0`, GitHub release, Homebrew formula, after Nini's OK | Backlog |
