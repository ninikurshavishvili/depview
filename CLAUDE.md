# CLAUDE.md — depview

depview is a Swift 6 command-line tool that shows Swift package and Xcode
dependency graphs. Current work: CocoaPods support and `depview migrate`.

## Before any change

1. Read `docs/README.md`. `docs/` is the source of truth; if code and docs
   disagree, fix one of them in the same PR.
2. Find the work in `docs/USER_STORIES.md` (milestones `M0`–`M11`). New
   behaviour needs a requirement, a story with Given/When/Then criteria, and
   tasks before it is built.
3. Follow `docs/ENGINEERING_GUIDELINES.md` (layers, no new dependencies, network
   behind protocols) and `docs/CLI_DESIGN_GUIDELINES.md` (cite `D-` rules).

## Commits and pull requests

Follow `docs/AUTOMATED_COMMITS.md` exactly:

- Real commits only. Never empty, churn, revert-for-count or backdated commits.
- Author: `Nini Kurshavishvili <95223541+ninikurshavishvili@users.noreply.github.com>`,
  set with `git config` in this repository. End each message with
  `Co-Authored-By: Claude <noreply@anthropic.com>`.
- One branch and one PR per milestone. Never push to or force-push `main`.
  Never merge your own PR.
- Run `swift build` and `swift test` after every commit.
- Update task status in `docs/USER_STORIES.md` and `CHANGELOG.md` in the same PR.

## Code rules worth repeating

- Keep `swift-tools-version: 6.0` so Xcode 16.0 (Homebrew users) can build.
- Every new error: message, hint and exit code in `DepViewError`.
- Never call a mutating method inside `#expect`; bind the result first.
- Never add a mapping-table entry without a `sourceLink` you actually opened.
- Tests never touch the network.

## When you finish a session

Stop and report: PR link, list of commits, CI status, anything Nini must
decide or check by hand.
