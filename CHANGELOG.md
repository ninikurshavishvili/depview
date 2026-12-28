# Changelog

Every notable change to depview. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

## 1.5.0 (2026-12-28)

### Added

- `depview open` shows the graph as a page in your browser. Choose a package to see every path to it and who uses it directly, what goes away if you remove it, and what must stop using it first.
- The page also shows which direct dependencies bring in the most, and for projects with pods, `migrate`'s status and next step for each. It uses depview's own list and the answers `migrate` found in the last 24 hours, never the network.
- A project with more than 60 packages opens with its direct dependencies, and a search field finds any package. The page works with the keyboard and in dark mode, and has labels for screen readers.
- The page is one HTML file that loads nothing from the network and has no paths from your Mac in it, so you can share it. `--output <file>` writes it without opening it.
- `depview migrate --plan` prints the order to move in: the pods that can move now, in small steps, with the pods that share a dependency together, then the pods to solve, the ones that hold back the most first. `--markdown` makes it a checklist.
- The JSON gains `waitsFor` for each pod: the pods that hold it back, sorted by name. Waiting pods come before the other ready ones, and their `nextStep` starts with what to solve. `status` stays `ready`, `summary.ready` still counts every ready pod, and `--fail-on` works as before.
- depview's list covers ten more Firebase subspecs: AnalyticsWithoutAdIdSupport, AppCheck, AppDistribution, Database, DynamicLinks, Functions, InAppMessaging, Installations, MLModelDownloader and Performance. With Functions covered, all 27 of ProteGO-Safe's pods can move.
- When `swift` takes longer than two seconds, depview says on stderr what it's waiting for, and "downloading" only when SwiftPM really downloads. In a terminal the line shows the seconds and the package on its way, and disappears before the answer. In a pipe, a CI log or with `NO_COLOR` it prints once, with a second line if a download starts later. stdout is the same as before.

### Changed

- `depview migrate` counts only the pods that can move now. A pod with a Swift package waits while a pod that stays in CocoaPods still needs it, because the library would be in the app twice. ProteGO-Safe's 26 of 27 was really 12, with 14 waiting for Firebase.
- Waiting pods have their own group, `» Waiting`, before Ready, in the text, in Markdown and on the page, and say which pod to solve first. The summary says how many wait, and for what.
- Reading a Swift package leaves its folder as it was. A package without `.build` gets its downloads kept in `~/Library/Caches/depview/packages`, for the next run too; before, depview left a new `.build` in the project. `Package.resolved` is put back as it was, or removed if there was none.
- A repository address too long for its column stays whole, on a line that fits in 80 columns.

### Fixed

- After Ctrl-C, `swift` went on downloading in the background. Now it stops together with depview.
- A local pod whose `:path` is absolute or starts with `~/` is read from that folder. depview looked for it inside the project, so `migrate` said to add a `Package.swift` to a folder that doesn't exist.
- A link to a project's folder shows the whole project. For an app with pods, depview left out its Swift packages.
- Pods that depend on each other in a circle get the same report on every run.

## 1.4.0 (2026-12-24)

### Added

- `depview migrate` looks up the pods its own list doesn't cover: their repositories from their podspecs, and on GitHub whether a release has a Swift package. Two new statuses come from it, No SwiftPM and Abandoned. It says so before it starts; `--offline` skips it.
- Answers are kept for 24 hours in `~/Library/Caches/depview`; `--refresh` asks again. `GITHUB_TOKEN` raises GitHub's limit, when it's set.
- Pods from a private spec repository are never looked up. A pod that couldn't be checked is Unknown, with the reason and what to do.
- `--fail-on <status>` makes `migrate` exit with 1 when a pod has that status, for CI. The README has a GitHub Actions example.

### Changed

- `depview migrate` uses the network unless you pass `--offline`. In 1.3.0 it never did.

## 1.3.0 (2026-12-23)

### Added

- `depview migrate` tells, for each pod in `Podfile.lock`, whether it can move to Swift Package Manager: Ready, Partial, Local or Unknown, grouped with the worst first, each with what to do next. `--markdown` prints a table for an issue, `--json` prints it for scripts, and `--verbose` adds next steps for ready pods.
- The answers come from a list of 38 entries for widely used pods and Firebase subspecs, compiled into depview, each with a link to the `Package.swift` that proves it. `migrate` doesn't use the network yet, so pods that aren't in the list are Unknown.
- A pod that only comes in through ready pods, like FirebaseCore through Firebase, is ready too, with nothing to add.
- Three or more pods that are Unknown for the same reason print as one list, so an app with many unlisted pods gets a short report.

### Changed

- The README's opening covers CocoaPods, and shows `migrate` on an open-source app.

## 1.2.0 (2026-12-17)

### Added

- CocoaPods: depview reads `Podfile.lock`, with no Ruby or CocoaPods needed: pods with their versions and dependencies, subspecs grouped under their pod, and local, branch, commit and tag pins.
- A `Podfile.lock` next to an `.xcworkspace` or `.xcodeproj` puts the pods in the same graph as the Swift packages. A folder with only a `Podfile.lock`, or the path to one, shows just the pods.
- `tree` tags each pod with a dim `pod`, and its summary counts pods and Swift packages apart: `13 packages (4 pods, 9 Swift packages)`.
- `--subspecs` shows each subspec, like `Firebase/Analytics`, on its own.
- `why` works on pods, and suggests pod names too.
- `stats` adds a `Sources` line for projects with pods, and reads pod licenses from `Pods/<Name>/`. Its JSON gains `pods`.
- The JSON export gains `source`: `spm` or `pod`, and `null` for the project itself. `schemaVersion` stays 1.
- `docs/`, the source of truth for CocoaPods support and `depview migrate`:
  - `docs/README.md`: the docs index, the order of precedence and the identifiers.
  - `docs/PRODUCT_REQUIREMENTS.md`: what depview does today, the CocoaPods goal, and the `FR-` and `NFR-` requirements.
  - `docs/USER_STORIES.md`: milestones `M0`–`M7`, user stories with acceptance criteria, and tasks.
  - `docs/CLI_DESIGN_GUIDELINES.md`: how depview's output looks and reads (`D-` rules).
  - `docs/ENGINEERING_GUIDELINES.md`: architecture, testing, network rules and release steps.
  - `docs/AUTOMATED_COMMITS.md`: commit rules and the planned commit log for every milestone.
- `CLAUDE.md`, what Claude reads before changing depview.
- This changelog.

### Changed

- A CocoaPods workspace without a `Podfile.lock` warns that its pods aren't shown and says to run `pod install`, instead of saying CocoaPods support is coming.
- The README has a banner, badges, screenshots recorded with vhs from the tapes in `Assets/tapes`, and a CocoaPods section.

## 1.1.0 (2026-11-03)

### Added

- `tree` prints a summary next to the project name: packages, direct dependencies, levels, and how many follow a branch or a commit.
- `tree` adds `+N` after a package: the number of packages that only it brings in.
- `why` starts with what every path goes through and who uses the package directly, then lists the paths.
- `stats` adds local and downloaded counts, licenses read from license files, the heaviest direct dependencies, and warnings for packages on a branch or a commit.
- Packages pinned to a branch or a commit show `branch main` or `commit 0687f71`, read from `Package.resolved`, instead of SwiftPM's `unspecified`.
- The JSON export gains `pin` and `license`.

### Changed

- `tree` folds packages already shown into one `↑` line per parent.
- `tree` colours local packages magenta and branch or commit pins yellow.
- `why` lists the 5 shortest paths instead of 20; `--all` still lists every path.

## 1.0.0 (2026-11-02)

### Added

- `depview tree`, the default command: a Swift package's dependency tree, read with `swift package show-dependencies`, with `--depth`, `--no-versions` and `--no-color`. Colours are off when the output is piped or `NO_COLOR` is set.
- `depview why <package>`: every path from the project to a package, shortest first, up to 20 unless `--all`.
- `depview stats`: package counts, the maximum depth and the most shared package, as text or `--json`.
- `depview export`: the graph as Mermaid, DOT or JSON, printed or written to a file with `--output`.
- Xcode projects (`.xcodeproj` and `.xcworkspace`). Direct packages come from `project.pbxproj`, versions from `Package.resolved` (v1 to v3), and links between packages from the manifests of the copies in DerivedData. Test-only and trait-gated dependencies are left out, as in SwiftPM.
- `--derived-data` for projects built with `xcodebuild -derivedDataPath`, and a warning when Xcode hasn't resolved the packages yet.
- Exit codes: 1 when the input needs fixing, 2 when a tool depview runs failed, 64 for a wrong command line. Every error comes with a hint, and SwiftPM failures show only their error lines.
- Snapshot tests, `Scripts/make-fixtures.sh` to rebuild the fixtures from real SwiftPM output, and CI on Xcode 16.0 and the latest Xcode.
- The README, the demo recording and the MIT license.
