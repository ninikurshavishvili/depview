# Automated commits and the commit log plan

How Claude contributes to depview: the rules, the daily routine, and the
planned commit log for every milestone. **Automate the work, never the count.**

## 1. Rules

- Every commit is a real change a reviewer would accept on its own: code, a
  test, a fixture, a fix, or docs that describe the code.
- Never: empty commits, whitespace or formatting churn, commit-and-revert,
  backdated commits, or splitting one line across commits. GitHub's
  Acceptable Use Policies prohibit automated inauthentic activity.
- Every commit builds, and keeps `swift test` green where possible.
- Never push to `main`, never force-push `main`, never merge your own PR.

## 2. Commit anatomy

```text
Group subspecs under their pod                ← imperative, ≤ 72 characters

Firebase/Analytics and Firebase/Core become one Firebase node, whose
children are the subspecs' external dependencies. --subspecs keeps them
apart. Covers US-01/AC2, AC3.

Co-Authored-By: Claude <noreply@anthropic.com>
```

- Subject says what changed; body says why, and which `US-`/`T-` it covers.
- Order inside a PR: fixtures → model → parser/logic → tests → wiring → docs.

## 3. Author identity (so commits count on the graph)

- Author: `Nini Kurshavishvili <95223541+ninikurshavishvili@users.noreply.github.com>`.
- Set it per repository before the first commit:
  `git config user.name "Nini Kurshavishvili"` and
  `git config user.email "95223541+ninikurshavishvili@users.noreply.github.com"`.
- Note: some existing depview commits use a university address. They only
  count if that address is added in GitHub → Settings → Emails.

GitHub counts a commit when it is on the default branch (directly or after a
PR merges), its author email belongs to the account, and the repository is not
a fork. Allow up to 24 hours. **Merge PRs with "Rebase and merge"** so each
commit lands on `main`; "Squash and merge" turns the whole PR into one commit.

## 4. The daily routine

```text
1. Read CLAUDE.md, docs/README.md, and the next Backlog milestone in USER_STORIES.md
2. git switch main && git pull; create the milestone branch (or continue its open PR branch)
3. Work through the milestone's planned commits (section 5), adjusting to reality
4. swift build && swift test after every commit; fix with new commits
5. Push; open or update the PR: "M<n>: <title>", list US-/T- IDs, what was tested, what to check by hand
6. Update task status in USER_STORIES.md and CHANGELOG.md in the same PR
7. Stop. Report: PR link, commit list, CI status, anything to decide
```

Nini reviews, tries it on a real project, and merges with **Rebase and merge**.

## 5. Planned commit log

Planned, not fixed: real work may need a commit more or less. Never add a
commit just to match a number.

### M0 — Docs (branch `docs/source-of-truth`) · ~5 commits

1. Add docs index with precedence and identifiers
2. Add product requirements for CocoaPods support
3. Add milestones, user stories and tasks
4. Add CLI design and engineering guidelines
5. Add automated commits guideline, CLAUDE.md and CHANGELOG

### M1 — Read Podfile.lock (branch `feat/pods-loader`) · ~9 commits

1. Add Podfile.lock fixtures: tiny, subspecs, external, quoted, invalid
2. Add PodfileLock reader for CocoaPods' YAML subset
3. Parse PODS entries with versions and dependencies
4. Read DEPENDENCIES as the project's direct pods
5. Read EXTERNAL SOURCES and CHECKOUT OPTIONS as local, branch and commit pins
6. Add PodsLoader that builds a DependencyGraph
7. Group subspecs under their pod, with an option to keep them
8. Add unreadablePodfileLock error with a hint
9. Update stories and CHANGELOG for M1

### M2 — One graph, v1.2.0 (branch `feat/pods-graph`) · ~10 commits

1. Add source to DependencyNode, defaulting to SwiftPM
2. Detect Podfile.lock next to a workspace, or as the argument
3. Merge pods into the Xcode project graph
4. Add a combined pods-and-packages fixture
5. Tag pods in the tree and count them in the summary
6. Add source to JSON export
7. Count pods in stats and read their licenses from Pods/
8. Make why work on pods, with tests
9. Document CocoaPods support in the README
10. Release 1.2.0: version, CHANGELOG

### M3 — migrate, offline (branch `feat/migrate-offline`) · ~11 commits

1. Add MigrationStatus with descriptions and next steps
2. Add mapping table schema and loader
3. Require a source link for every mapping entry
4. Seed the mapping table with verified entries (may be several commits, one per group of pods)
5. Add MigrationAdvisor for offline facts
6. Test every status with small fixtures
7. Add text renderer for the migration report
8. Add Markdown and JSON renderers with snapshots
9. Add the migrate command with --offline, --markdown and --json
10. Explain migrate in --help and the README
11. Update stories and CHANGELOG for M3

### M4 — Online checks (branch `feat/migrate-online`) · ~11 commits

1. Add HTTPClient protocol and a test fake
2. Find a pod's source repository from its podspec
3. Check a repository for Package.swift at a release tag
4. Detect archived and inactive repositories
5. Use GITHUB_TOKEN and handle rate limits as Unknown
6. Cache online facts for 24 hours, with --refresh
7. Announce network use before checking
8. Wire online facts into migrate
9. Add --fail-on for CI
10. Add a CI example to the README
11. Update stories and CHANGELOG for M4

### M5 — Release v1.3.0 (branch `release/v1.3.0`, before M4) · ~5 commits

1. Record the migrate tape on an open-source CocoaPods app
2. Add the migrate screenshot to the README
3. Release 1.3.0: version, CHANGELOG
4. *(tag and GitHub release after merge)*
5. *(homebrew-tap repository)* Update depview formula to 1.3.0

### M6 — Survey (branch `docs/survey`) · ~6 commits

1. Add the survey repository list, pinned to commits
2. Add the survey script
3. Add survey results JSON
4. Write up the CocoaPods survey: method, results, limits
5. Add a chart for the write-up
6. Draft the LinkedIn post

### M7 — Upstream PRs (in other repositories)

Commits follow each project's own guidelines. Typical: *Add Package.swift*,
*Add SwiftPM build to CI*, *Document Swift Package Manager installation*.
Track each PR in `docs/survey/contributions.md`.

### M8 — Migration order (branch `feat/migrate-order`) · ~8 commits

1. Find the pods each Ready pod waits for
2. Count only pods that can move now
3. Show waiting pods in text, Markdown and JSON
4. Cover more Firebase subspecs in the mapping table
5. Group the pods that must move together
6. Add --plan to depview migrate
7. Explain waiting pods and --plan in the README
8. Update stories and CHANGELOG for M8

### M9 — Progress (branch `feat/load-progress`) · ~6 commits

1. Report what swift prints while it runs
2. Add LoadProgress for slow loads
3. Show progress when reading a project
4. Keep SwiftPM's files out of the project folder
5. Explain the first run in the README
6. Update stories and CHANGELOG for M9

### M10 — Interactive page (branch `feat/open-page`) · ~9 commits

1. List the packages that come only through one dependency
2. Add PageModel with the answers the page shows
3. Add HTMLRenderer and the page's graph view
4. Add search, and start large graphs collapsed
5. Add the remove and brings-in views
6. Add the migration view
7. Add depview open
8. Document depview open in the README
9. Update stories and CHANGELOG for M10

### M11 — Release v1.5.0 (branch `release/v1.5.0`) · ~4 commits

1. Show waiting pods on the page
2. Record the migrate and page images
3. Release 1.5.0: version, CHANGELOG
4. *(tag, GitHub release and Homebrew formula after merge)*

**M0–M7: about 55 commits in depview across 7 pull requests**, plus upstream
work. At one milestone per working day, that is roughly two weeks.

## 6. Reviewing an automated PR

- [ ] Each commit is a real, self-contained change with a clear message
- [ ] CI green on Xcode 16.0 and latest
- [ ] Output checked against the CLI design checklist
- [ ] Tried on a real project (`depview tree`, `depview migrate`)
- [ ] Stories, tasks and CHANGELOG updated
- [ ] Merge with **Rebase and merge**
