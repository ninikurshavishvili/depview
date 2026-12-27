# depview documentation

These documents are the single source of truth for where depview is, where it
is going, and how it is built. If the code and a document disagree, one of
them has a bug: fix the code, or update the document in the same pull request.

## Documents

| Document | Answers |
| --- | --- |
| [PRODUCT_REQUIREMENTS.md](PRODUCT_REQUIREMENTS.md) | What depview does today, the CocoaPods goal, `FR-`/`NFR-` requirements |
| [USER_STORIES.md](USER_STORIES.md) | Milestones `M0`–`M11`, stories `US-`, acceptance criteria, tasks `T-`, status |
| [CLI_DESIGN_GUIDELINES.md](CLI_DESIGN_GUIDELINES.md) | How depview's output looks and reads (`D-` rules) |
| [ENGINEERING_GUIDELINES.md](ENGINEERING_GUIDELINES.md) | Architecture, testing, network rules, release steps |
| [AUTOMATED_COMMITS.md](AUTOMATED_COMMITS.md) | Commit rules, the planned commit log for every milestone, the daily routine |
| [PLAN_1_5_0.md](PLAN_1_5_0.md) | How three chats build v1.5.0 at the same time, and which files each may change |

## Order of precedence

1. Product requirements
2. User stories and acceptance criteria
3. CLI design guidelines
4. Engineering guidelines
5. Automated commits

## Identifiers

| Prefix | Meaning | Example |
| --- | --- | --- |
| `M` | Milestone, one pull request (sometimes two) | `M1` Read Podfile.lock |
| `FR-nn` / `NFR-nn` | Requirement | `FR-03` Group subspecs |
| `US-nn` | User story | `US-05` Migration report |
| `US-nn/ACn` | Acceptance criterion | `US-05/AC2` |
| `T-nn` | Task | `T-17` Seed the mapping table |
| `D-nn` | CLI design rule | `D-03` Every error has a hint |

IDs are permanent. Never reuse or renumber one; mark it **Withdrawn** instead.

## Status values

| Status | Meaning |
| --- | --- |
| **Done** | Merged to `main`, tests green |
| **In progress** | On a branch or in an open pull request |
| **Backlog** | Agreed, not started |
| **Blocked** | Waiting on something named in the task |
