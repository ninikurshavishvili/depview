# Plan for v1.5.0: three chats in parallel

v1.5.0 makes `depview migrate` honest about what can move *now*, stops slow
runs from looking frozen, and adds `depview open`, an interactive page of the
graph. Three milestones run at the same time, each in its own Claude chat, git
worktree, branch and pull request. A fourth, short one joins them and releases.

What to build is in [USER_STORIES.md](USER_STORIES.md) (`M8`–`M11`). This file
says how to build it side by side without conflicts.

## Who does what

| Chat | Milestone | Branch | Result |
| --- | --- | --- | --- |
| 1 | M8 Migration order | `feat/migrate-order` | `migrate` says what moves now, what waits and for what; `--plan` |
| 2 | M9 Progress | `feat/load-progress` | A slow first run says what it's doing, and leaves the project untouched |
| 3 | M10 Interactive page | `feat/open-page` | `depview open` shows the graph in the browser |
| Main | M11 Release | `release/v1.5.0` | Waiting pods on the page, README images, version, Homebrew |

```text
plan merged ──┬── M8  migrate order ──┐
              ├── M9  progress ───────┼── M11 join and release 1.5.0
              └── M10 open page ──────┘
```

M8, M9 and M10 can merge in any order. M11 starts when all three are on `main`.

## Files each chat may change

A chat changes only the files in its own row, and may read everything. New test
files belong to the chat that adds them.

| | M8 Migration order | M9 Progress | M10 Interactive page |
| --- | --- | --- | --- |
| Core | `Queries/Migration/*`, `Renderers/MigrationRenderer.swift`, `Resources/pod-spm-map.json` | `Loaders/SwiftCLI.swift`, `Loaders/SPMLoader.swift`, `Loaders/XcodeLoader.swift`, `Loaders/Xcode/ManifestReader.swift`, new `Loaders/LoadProgress.swift` | `Queries/Dominators.swift`, new `Queries/PageModel.swift`, new `Renderers/HTMLRenderer.swift`, new `Resources/page.html`, `DepViewError.swift` |
| Commands | `Migrate.swift` | `Options.swift` | new `Open.swift`, `DepView.swift` (the `subcommands` list only) |
| Package | — | — | `Package.swift` (the new resource only) |
| Tests | `Migration*Tests`, `MigrateCommandTests`, `MappingTableTests`, their fixtures | `SPMLoaderTests`, `XcodeLoaderTests`, `XcodeFilesTests`, new `LoadProgressTests` | `DominatorsTests`, `ErrorTests`, new `PageModelTests`, `HTMLRendererTests`, `OpenCommandTests` |
| README | "migrate" | "How it works" | "Features" and a new "open" section after "export" |

Four files are shared. Each chat edits only its own part of them:

- `docs/USER_STORIES.md`: the task rows of its own milestone. **Not** the
  Roadmap table; M11 updates that.
- `CHANGELOG.md`: the text under its own heading in Unreleased. M11 sorts the
  entries into Added, Changed and Fixed.
- `docs/PRODUCT_REQUIREMENTS.md`, `docs/CLI_DESIGN_GUIDELINES.md`: only to fix a
  mistake in its own requirements or rules, and the pull request says so.

Nobody changes `TestHelpers.swift`, `Graph.swift` or the version string. If a
chat can't finish without a file outside its row, it stops and asks Nini.

## What the parts agree on

These names are fixed, so M11 can join the parts:

- **M8 adds** `MigrationItem.waitsFor: [String]`: the pods that keep a Ready pod
  in CocoaPods, sorted by name, empty when it can move now. JSON key `waitsFor`.
- **M8 keeps** `MigrationStatus` as it is. Waiting is not a seventh status, so
  `--fail-on` and scripts that read the JSON keep working.
- **M9 keeps** `ProjectOptions.loadGraph()` as it is for its callers.
- **M10 uses** today's `MigrationReport` and doesn't wait for `waitsFor`. It
  leaves one place in `PageModel` where M11 adds it.

## Steps for Nini

1. Merge the plan's pull request with **Rebase and merge**.
2. Start the three chats. Each opens its own pull request.
3. For each pull request: wait for both Xcode checks, try the commands under
   "Check by hand" in its description, then **Rebase and merge**.
4. When all three are merged, start M11 in the main chat.
