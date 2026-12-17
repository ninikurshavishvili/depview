# Changelog

Every notable change to depview. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

### Added

- depview's core reads `Podfile.lock`, with no Ruby or CocoaPods needed: pods with their versions and dependencies, subspecs grouped under their pod, and local, branch, commit and tag pins. The commands don't show pods yet.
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

- The README has a banner, badges, and screenshots recorded with vhs from the tapes in `Assets/tapes`.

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
