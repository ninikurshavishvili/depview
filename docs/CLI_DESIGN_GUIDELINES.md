# CLI design guidelines

depview's output is its interface. These rules write down the style v1.1.0
already has, and extend it to pods and the migration report. Each rule has an
ID (`D-nn`) to cite in reviews.

## Principles

1. **Answer first.** The first line tells the user what they asked. Details follow.
2. **Plain words.** "every path goes through Models", not "dominated by".
3. **Never guess.** If depview can't confirm something, it says *unknown* and why.
4. **Read-only and safe.** depview never changes a project. Network use is opt-out and always announced.
5. **Same input, same output.** Sorted, stable, diff-friendly.

## Rules

| ID | Rule |
| --- | --- |
| D-01 | **Summary next to the root.** Every command starts with a one-line answer: counts for `tree`, the conclusion for `why`, the totals for `migrate`. |
| D-02 | **Plain language.** Short sentences, no jargon a junior iOS developer wouldn't know. Use the user's words: pod, package, version, branch. |
| D-03 | **Every error has a message and a hint.** `DepViewError.hint` is not optional, so a new case can't ship without one. Messages say what happened; hints say what to do next. |
| D-04 | **Colour means something, and is never the only signal.** Colours turn off for pipes, files and `NO_COLOR`. Every coloured meaning also appears as text (a tag, a word, a symbol). |
| D-05 | **Deterministic.** Sort by name (case-insensitive) unless an order carries meaning (worst status first, shortest path first). |
| D-06 | **Colour palette.** Local packages magenta, releases cyan, branch/commit pins yellow (existing). Pods: the version in the release/branch colour as usual, followed by a dim `pod` tag. Migration statuses: Ready green, Partial yellow, No SwiftPM red, Abandoned red bold, Local magenta, Unknown dim. |
| D-07 | **JSON is a contract.** Only additive changes in a minor release (`source`, new fields). Renames or removals need a major version. Every JSON output has a snapshot test. |
| D-08 | **Exit codes.** 0 success; 1 something on the user's side (including `--fail-on` matches); 2 a tool or the network failed in a way that stops the command; 64 wrong command line. An Unknown pod is not a failure. |
| D-09 | **Every finding has a next step.** The migration report never lists a problem without saying what to do about it. |
| D-10 | **Say when depview uses the network.** `migrate` prints one dim line first: `Checking 42 pods online (GitHub, CocoaPods CDN). --offline to skip.` |
| D-11 | **80 columns.** Wrap or truncate with `…` so output fits a standard terminal; full values are in `--json`. |
| D-12 | **Symbols with words.** `✓ Ready`, `~ Partial`, `✗ No SwiftPM`, `† Abandoned`, `⌂ Local`, `? Unknown`. Ready pods that have to wait: `» Waiting`. No emoji. |
| D-13 | **Help text is a sentence.** Every option's help says what it does, in the same voice as the README. |
| D-14 | **Screenshots are real.** README images come from vhs tapes in `Assets/tapes`, run on a real open-source project. |
| D-15 | **Never look frozen.** Work that takes longer than two seconds says on stderr what it's waiting for. Only a terminal gets a line that updates in place. |
| D-16 | **"Can move now" means now.** Count a pod only when nothing that stays in CocoaPods still needs it. |
| D-17 | **The page is a view of the same answers.** It uses the words, symbols and colour meanings of the terminal output, and never shows a number the commands don't. |

## Migration report: target layout

```text
$ depview migrate
Checking 14 pods online (GitHub, CocoaPods CDN). --offline to skip.

MyApp: 9 of 14 pods can move to Swift Package Manager now.

✗ No SwiftPM (2)
  LegacyCharts 3.2.1        github.com/acme/LegacyCharts
                            → Ask upstream, use a fork, or replace it. Issues: github.com/acme/LegacyCharts/issues
  OldKeychain 1.0.4         github.com/someone/OldKeychain
                            → Ask upstream, use a fork, or replace it.
† Abandoned (1)
  ZipTool 0.9.0             archived on GitHub, no Swift package
                            → Replace it.
~ Partial (1)
  BigSDK 8.4.0              Swift package from 9.0.0 (major update)
                            → Plan the 8 → 9 upgrade, then add github.com/big/BigSDK, product BigSDK.
⌂ Local (1)
  DesignKit                 ../DesignKit
                            → Add a Package.swift to ../DesignKit.
✓ Ready (9)
  Alamofire 5.8.1           github.com/Alamofire/Alamofire, product Alamofire
  …
```

*The names above are placeholders for layout only.*

Order: worst status first; inside a status, by name. Ready pods print one line
each with no arrow line unless `--verbose`.

## Tree with pods: target layout

```text
MyApp  23 packages (14 pods, 9 Swift packages) · 6 direct · 4 levels
├── Alamofire 5.8.1 pod
├── Firebase 11.4.0 pod  +6
│   └── …
└── Kingfisher 8.1.0
```

## Review checklist

- [ ] First line answers the question (`D-01`)
- [ ] Every new error has a message, a hint and the right exit code (`D-03`, `D-08`)
- [ ] Output readable with `NO_COLOR=1` (`D-04`)
- [ ] Output identical on two runs (`D-05`)
- [ ] JSON change is additive and has a snapshot (`D-07`)
- [ ] Every finding has a next step (`D-09`)
- [ ] Fits 80 columns (`D-11`)
