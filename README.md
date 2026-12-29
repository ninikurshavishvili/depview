<p align="center">
  <img src="Assets/banner.png" alt="depview: Why is this library in my app? Dependency trees for Swift packages and Xcode projects, in your terminal." width="100%">
</p>

<p align="center">
  <a href="https://github.com/ninikurshavishvili/depview/actions/workflows/ci.yml"><img src="https://github.com/ninikurshavishvili/depview/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/ninikurshavishvili/depview/tags"><img src="https://img.shields.io/github/v/tag/ninikurshavishvili/depview?sort=semver&label=version&color=F2C744" alt="Latest version"></a>
  <a href="https://github.com/ninikurshavishvili/homebrew-tap"><img src="https://img.shields.io/badge/Homebrew-tap-FBB040?logo=homebrew&logoColor=white" alt="Install with Homebrew"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ninikurshavishvili/depview?color=blue" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#migrate">Moving from CocoaPods</a> ·
  <a href="#xcode-projects">Xcode projects</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#contributing">Contributing</a>
</p>

Xcode shows your packages as a flat list. **depview** shows who depends on whom, for a Swift package or a whole Xcode app, CocoaPods included, and answers the question you actually have: *why is this package here, and where do I remove it?*

Still on CocoaPods? [`depview migrate`](#migrate) tells you which pods can move to Swift Package Manager, and what to add for each.

<p align="center">
  <img src="Assets/demo.gif" alt="depview tree, depview why SwiftSoup and depview stats running on Ice Cubes, an open-source Mastodon app" width="680">
</p>
<p align="center"><sub>Recorded with <a href="https://github.com/charmbracelet/vhs">vhs</a> on <a href="https://github.com/Dimillian/IceCubesApp">Ice Cubes</a>. The GIF skips the few seconds depview spends reading the Xcode project; the output is unedited.</sub></p>

## Features

- **Answers "why".** `depview why` finds the packages that every path to a dependency goes through, and who uses it directly, so you know where to remove it.
- **A tree you can read.** Each package is printed once, repeats fold into a `↑` line, and `+N` shows how many packages each dependency brings in on its own.
- **A picture you can click.** `depview open` shows the graph in your browser: every path to a package, what goes away if you remove it, and which pods can move. It's one file that works offline.
- **Xcode projects too.** It reads `.xcodeproj` and `.xcworkspace` files, local packages included, without building or changing anything.
- **CocoaPods too.** It reads `Podfile.lock`, so an app moving from CocoaPods to SwiftPM sees its pods and its Swift packages in one graph.
- **A migration plan.** `depview migrate` tells, for each pod, whether it can move to Swift Package Manager now, what it waits for and what to do next. `--plan` puts the moves in order, each small enough for a pull request.
- **A health check.** Licenses from each package's license file, the heaviest dependencies, and packages that follow a branch instead of a release.
- **Export.** Mermaid, Graphviz DOT or JSON, for docs, diagrams and CI.
- **Made for scripts.** JSON output, `NO_COLOR` support, clear exit codes, and every error comes with a hint.

## Install

```bash
brew install ninikurshavishvili/tap/depview
```

Homebrew builds depview on your Mac, so it needs Xcode 16 or later. depview runs on macOS 13 or later.

<details>
<summary>Build from source</summary>

```bash
git clone https://github.com/ninikurshavishvili/depview.git
cd depview
swift build -c release
.build/release/depview --help
```

</details>

<details>
<summary>Shell completion</summary>

depview prints completion scripts for zsh, bash and fish. For zsh:

```bash
mkdir -p ~/.zsh/completions
depview --generate-completion-script zsh > ~/.zsh/completions/_depview
```

Then add `fpath=(~/.zsh/completions $fpath)` to your `~/.zshrc`, before `compinit` runs. For fish:

```bash
depview --generate-completion-script fish > ~/.config/fish/completions/depview.fish
```

</details>

## Usage

Every command takes the project as its last argument: a folder with `Package.swift`, an `.xcodeproj`, an `.xcworkspace` or a `Podfile.lock`, or the path to one of them. Without one, depview uses the current folder.

| Command | Answers |
|---|---|
| [`depview tree`](#tree) | What does my project depend on? |
| [`depview why <package>`](#why) | Why is this package here, and where do I remove it? |
| [`depview stats`](#stats) | How big is the graph, which licenses are in it, and what should I watch out for? |
| [`depview export`](#export) | Can I get the graph as a diagram or as JSON? |
| [`depview open`](#open) | Can I see the graph, click through it, and try removing something? |
| [`depview migrate`](#migrate) | Which pods can move to Swift Package Manager, [in what order](#what-to-move-first), and what do I do about the others? |

### tree

Prints the dependency tree, with a summary next to the project's name. `depview` on its own does the same.

<p align="center">
  <img src="Assets/tree.png" alt="depview tree on Ice Cubes: 31 packages, 16 direct, 9 levels, 1 on a branch, with each package printed once and +N next to the packages that bring in others" width="620">
</p>

- **Each package is shown once.** When it comes up again, it joins the `↑` line under that parent instead of being printed again.
- **`+N`** counts the packages that are there only because of that one: remove it, and they go too. DesignSystem's `+5` are Nuke, EmojiText and what it uses, and Gifu.
- **Colors:** your own local packages are magenta, releases cyan, and a package that follows a branch or a single commit is yellow, because it can change without a new version.

`--depth <n>` stops after n levels, `--no-versions` hides versions, and `--no-color` turns colors off. Colors are also off when the output goes to a file or a pipe, or when `NO_COLOR` is set.

### why

Answers why a package is in your project: how many paths pull it in, which packages every one of them goes through, and who uses it directly. Then it lists the shortest paths.

<p align="center">
  <img src="Assets/why.png" alt="depview why SwiftSoup: pulled in by 214 paths, and every one goes through Models. Only Models uses it directly, so that's where to remove SwiftSoup." width="100%">
</p>

It takes a package's name or identity, ignoring case, and suggests close matches when there's no such package. It lists the 5 shortest paths; `--all` lists every one.

### stats

<p align="center">
  <img src="Assets/stats.png" alt="depview stats on Ice Cubes: package counts, licenses, the heaviest direct dependencies as a bar chart, and a warning that EmojiText follows a branch" width="100%">
</p>

Licenses come from each downloaded package's license file, so depview needs no network for them. A file it doesn't recognize, or no file at all, counts as unknown; depview never guesses. It's a starting point for a license review, not legal advice.

`--json` prints the same numbers as JSON.

### export

Writes the graph as [Mermaid](https://mermaid.js.org) (the default), [DOT](https://graphviz.org) or JSON, to the terminal or to a file with `-o`.

```bash
depview export --format mermaid -o dependencies.mmd
depview export --format dot | dot -Tsvg -o dependencies.svg
depview export --format json
```

This is Ice Cubes' graph, drawn by Graphviz from `depview export --format dot`. Click it to open it full size.

<p align="center">
  <a href="Assets/graph.svg"><img src="Assets/graph.svg" alt="Ice Cubes' full dependency graph drawn by Graphviz: 31 packages, with most arrows ending at Models" width="100%"></a>
</p>

The JSON lists every package once with its version, how that version was chosen (`release`, `branch` or `commit`), its URL, license, `source` (`spm` or `pod`) and dependencies.

GitHub draws Mermaid diagrams in Markdown files, so you can paste the output into a README between ` ```mermaid ` fences.

### open

Opens the graph as a page in your browser. Your project is on the left and the deepest packages are on the right.

<p align="center">
  <img src="Assets/open.png" alt="The page for VLC for iOS, with 24 packages: GTMSessionFetcher is chosen, every path to it from VLC is highlighted, and the panel lists the three packages that use it directly: GoogleAPIClientForREST, GoogleSignIn and GTMAppAuth." width="100%">
</p>

```bash
depview open
depview open --output graph.html
```

- **Why is it here?** Choose a package, and every path to it from your project is highlighted. The panel next to it says who uses it directly, as `why` does.
- **What if I remove it?** The packages that go away with it are crossed out; there are as many as `tree`'s `+N` says. If other packages use it too, the page marks the ones that must stop using it first.
- **What brings in the most?** Your direct dependencies as bars, by the packages only they bring in, as in `stats`.
- **Migration,** for projects with pods: each pod's status and next step, as in `migrate`. The page uses depview's own list and the answers `migrate` found in the last 24 hours, so run `depview migrate` first to have every pod checked.

With more than 60 packages, the page starts with your direct dependencies. Choose one to see what's above and below it, or search for any package by name. The arrow keys move between packages, Return chooses one and Escape clears the choice.

The page is one HTML file. It loads nothing from the network, sends nothing, and has no paths from your Mac in it, so you can send it to a teammate. It does have your project's name and the names, versions and web addresses of its packages. depview keeps it in `~/Library/Caches/depview`; `--output <file>` writes it where you want, without opening it.

### migrate

Reads `Podfile.lock` and tells, for each pod, whether it can move to Swift Package Manager now, or which pod it has to wait for. Pods are grouped by status, the worst first, and every pod that can't move yet says what to do next. [`--plan`](#what-to-move-first) prints the order to move them in.

<p align="center">
  <img src="Assets/migrate.png" alt="depview migrate on VLC for iOS: after checking 7 pods online, 10 of 15 pods can move to Swift Package Manager now, and 1 more waits for OneDriveSDK. Pods that are No SwiftPM, Abandoned, Unknown or Waiting have a next step, and the Ready pods have their package's URL and product." width="100%">
</p>

The report for the lock file in depview's tests, with `--offline`, shows two more statuses, Partial and Local:

```text
MyApp: 9 of 12 pods can move to Swift Package Manager now.

~ Partial (1)
  Moya 9.0.0                   Swift package from 10.0.0 (major update)
                               → Plan the 9 → 10 upgrade, then add
                                 github.com/Moya/Moya, product Moya, from
                                 10.0.0.
⌂ Local (1)
  MyLib                        ../MyLib
                               → Add a Package.swift to ../MyLib.
? Unknown (1)
  LegacyKit 1.4.0              Not in depview's list, and not checked online
                               → Look for a Package.swift in its repository.
✓ Ready (9)
  Alamofire 5.8.1              github.com/Alamofire/Alamofire, product Alamofire
  Charts 3.0.4                 github.com/danielgindi/Charts, product Charts
  Firebase 10.18.0             github.com/firebase/firebase-ios-sdk, product
                               FirebaseCrashlytics
  FirebaseCore 10.18.0         comes with Firebase
  …
```

| Status | Means |
|---|---|
| `» Waiting` | There's a Swift package, but a pod that stays in CocoaPods still needs this one. Add the package now and the library is in your app twice, so solve the pod it waits for first. |
| `✓ Ready` | Add the Swift package now: its URL, product and version are in the report. A pod that only comes in through ready pods, like FirebaseCore through Firebase, comes with their packages, so there's nothing to add. |
| `~ Partial` | There's a Swift package, but only after a major update, on a branch, or without every subspec you use. |
| `⌂ Local` | A pod from a folder in your repository (`:path`). Give it a `Package.swift`. |
| `✗ No SwiftPM` | The pod's repository has no Swift package that SwiftPM still opens. |
| `† Abandoned` | No Swift package, and the repository is archived or hasn't changed in 24 months. |
| `? Unknown` | depview couldn't tell, and the report says why: you're offline, or the pod is private, isn't on GitHub, or is only a download. |

depview answers from its own list of widely used pods with a Swift package, in [`pod-spm-map.json`](Sources/DepViewCore/Resources/pod-spm-map.json), and each entry links to the `Package.swift` that proves it. It looks up the other pods online: the podspec on CocoaPods' CDN says where the repository is, and GitHub whether a release from your locked version on has a `Package.swift`. If none has, it checks whether the repository is archived or inactive.

- **What it sends:** the names of public pods, to CocoaPods' CDN, and the addresses of their GitHub repositories, to GitHub. A pod from a private spec repository is never looked up. For a pod your Podfile takes from a GitHub repository with `:git`, GitHub gets that repository's address.
- **`--offline`** sends nothing. It uses depview's list and the answers from the last 24 hours.
- **`--refresh`** asks again. Otherwise depview keeps the answers for 24 hours, in `~/Library/Caches/depview`.
- **`GITHUB_TOKEN`** raises GitHub's limit, when it's set. Without one, GitHub answers 60 requests an hour, and depview uses one for each repository without a Swift package. The token goes only to GitHub's API.

A product is named only when the `Package.swift` makes it clear which one replaces the pod. Otherwise the pod says "several products", and `--verbose` lists them.

Only the subspecs your Podfile lists count, so `pod 'Firebase/Crashlytics'` is FirebaseCrashlytics, whatever it pulls in.

When three or more pods are Unknown for the same reason, or wait for the same pods, the text lists their names together and says what to do once. `--verbose` gives each waiting pod its own row, with the package to add later. A pod name too long for its column gets a line of its own.

`--markdown` prints a table to paste into an issue or a pull request, `--json` prints the report for scripts, and `--verbose` adds the next step for ready pods too. In the JSON, a waiting pod's `status` is `ready`, and `waitsFor` lists the pods that hold it back; it's empty for a pod that can move now.

For comparison: in 35 open-source apps checked in December 2026, 57% of the pods could move. [The survey](docs/survey/2026-12-cocoapods.md) has the method, the limits and every app.

#### What to move first

`depview migrate --plan` turns the report into steps that can each be a pull request of their own. This is the plan for another lock file in depview's tests, with `--offline`:

```text
MyApp: 2 of 9 pods can move to Swift Package Manager now.
5 more wait for other pods.

✓ Move now (1 step)
  1. Move together: Alamofire 5.8.1 and Moya 14.0.0
     They share Alamofire.
     → Add github.com/Alamofire/Alamofire, product Alamofire, from 5.8.1.
     → Add github.com/Moya/Moya, product Moya, from 14.0.0.

Then solve (2)
  LegacyAnalytics 2.1.0
    holds back 4 pods
    ? Unknown: Not in depview's list, and not checked online
    → Look for a Package.swift in its repository.
  LegacyKit 1.4.0
    holds back 1 pod
    ? Unknown: Not in depview's list, and not checked online
    → Look for a Package.swift in its repository.
```

- **Move now** lists the smallest steps first. Pods that share a dependency are one step: if only one of them moved, what they share would be in your app twice. A pod that comes with another isn't a step; the step says what it brings along.
- **Check first** marks a step whose pods use something that stays in CocoaPods for another pod.
- **Then solve** lists the pods that aren't ready, the ones that hold back the most first.

With `--markdown`, the plan is a checklist to paste into an issue.

#### In CI

`--fail-on` makes `migrate` exit with 1 when a pod has a status you don't want, so nobody adds a new blocker by accident. This GitHub Actions job also puts the report on the run's summary page:

```yaml
jobs:
  pods:
    runs-on: macos-26
    env:
      GITHUB_TOKEN: ${{ github.token }}
    steps:
      - uses: actions/checkout@v7
      - run: brew install ninikurshavishvili/tap/depview
      - run: depview migrate --markdown >> "$GITHUB_STEP_SUMMARY"
      - run: depview migrate --fail-on no-swiftpm --fail-on abandoned
```

The statuses are `no-swiftpm`, `abandoned`, `partial`, `local`, `unknown` and `ready`. A waiting pod counts as `ready`. A pod depview couldn't check is `unknown`, which passes unless you add `--fail-on unknown`.

## Xcode projects

For Swift packages, depview asks SwiftPM (`swift package show-dependencies`), which first downloads any packages it hasn't resolved yet. Xcode projects have no such command, so depview puts the graph together from:

- **project.pbxproj:** the packages your project adds, and the package folders in its navigator that a target links.
- **Package.resolved:** the version of each package.
- **DerivedData:** the packages Xcode downloaded. depview reads each one's `Package.swift` with `swift package dump-package` to find which packages it uses. Like SwiftPM, it leaves out dependencies that only tests or turned-off traits need.

So Xcode has to download the packages first. Open the project in Xcode once, or run:

```bash
xcodebuild -resolvePackageDependencies -project MyApp.xcodeproj
```

Until then, depview shows only your direct dependencies, with a warning. If you built with `xcodebuild -derivedDataPath <folder>`, pass the same folder with `--derived-data <folder>`.

For Xcode projects, depview doesn't download anything or change the project, so it works offline.

## CocoaPods

When a `Podfile.lock` sits next to your `.xcworkspace`, depview reads it too and puts your pods in the same graph as your Swift packages. A folder with only a `Podfile.lock`, or the path to one, shows just the pods:

```bash
depview tree Podfile.lock
```

```text
MyApp  7 pods · 1 direct · 5 levels
└── Firebase 10.18.0 pod                    +6
    ├── FirebaseAnalytics 10.18.0 pod       +1
    │   ├── FirebaseCore 10.18.0 pod
    │   │   └── GoogleUtilities 7.12.0 pod  +1
    │   │       └── PromisesObjC 2.3.1 pod
    …
```

- **In the tree,** a pod has a dim `pod` tag after its version, and the summary counts pods and Swift packages apart: `13 packages (4 pods, 9 Swift packages)`.
- **Subspecs,** like `Firebase/Analytics`, are shown as their pod. `--subspecs` shows each one on its own.
- **Versions and pins** come from the lock file: a pod from `:git` with a branch or a commit is yellow, like a Swift package, and a pod from `:path` is a local one.
- **`why`, `stats` and `export`** work on pods the same way. `stats` adds a `Sources` line, like `4 pods, 9 Swift packages`, and the JSON gives each package a `source`.
- **Licenses** come from each pod's folder in `Pods/`, when `pod install` has made one.

If a pod and a Swift package have the same name, which happens halfway through a move, both stay in the graph; the pod's id starts with `pod:`, as in `depview why pod:nanopb`.

depview doesn't run `pod` or read the `Podfile`. If there's no `Podfile.lock`, run `pod install` first.

## How it works

- **The first run:** for a Swift package, SwiftPM downloads the dependencies it doesn't have yet, which can take a few minutes in a large project. After two seconds depview says on stderr whether SwiftPM is downloading packages or only reading them; in a terminal the line shows the time and the package on its way, and disappears before the answer. Ctrl-C stops the download too.
- **Your project stays as it is:** a package that has a `.build` folder is read with it, so nothing is downloaded again. For any other package, depview keeps the downloads in `~/Library/Caches/depview/packages` for the next run; you can delete that folder at any time. SwiftPM may write `Package.resolved` while it runs, and depview puts it back as it was.
- **Every path goes through:** depview builds the graph's [dominator tree](https://en.wikipedia.org/wiki/Dominator_(graph_theory)) with Cooper, Harvey and Kennedy's *A Simple, Fast Dominance Algorithm*, the same idea compilers use for control flow. A package's chain of dominators is the list of packages that every path from your project to it has to pass through.
- **`+N`:** the number of packages a dependency dominates, meaning the packages you can only reach through it.
- **Branches and commits:** SwiftPM reports a package pinned to a branch or a commit as `unspecified`, so depview reads the pin from `Package.resolved`.
- **Licenses:** depview looks for a `LICENSE`, `LICENCE` or `COPYING` file and matches the license's own wording. When a file contains several licenses, the one that comes first wins.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Something to fix on your side, like a wrong path, an unknown package name, a missing `Podfile.lock` or a pod that `--fail-on` doesn't allow |
| 2 | A tool depview runs failed, like `swift` |
| 64 | The command itself is wrong, like a missing argument |

Every error comes with a hint for fixing it.

## Coming next

- Swift package support for some of the pods that hold back the most apps.

## Contributing

Issues and pull requests are welcome. To build and test:

```bash
swift build
swift test
```

Rendering tests compare against snapshot files in `Tests/DepViewCoreTests/Fixtures`. To update one, delete the file and run `swift test` again: it writes the new snapshot and fails once, so you can check it.

To add a pod to `migrate`'s list, add an entry to [`pod-spm-map.json`](Sources/DepViewCore/Resources/pod-spm-map.json), sorted by pod name, with a `sourceLink` to the `Package.swift` you opened, at the `minVersion` you give. Tests check that every entry has one.

The GIF and screenshots in this README are recorded with [vhs](https://github.com/charmbracelet/vhs) from the tapes in [`Assets/tapes`](Assets/tapes), so they always show real output.

## Acknowledgements

- [Ice Cubes](https://github.com/Dimillian/IceCubesApp) by Thomas Ricouard, the open-source Mastodon app used in most examples here, and [ProteGO-Safe](https://github.com/ProteGO-Safe/ios), the open-source app in the `migrate` screenshot.
- [Swift Argument Parser](https://github.com/apple/swift-argument-parser) for the command line, [vhs](https://github.com/charmbracelet/vhs) for the recordings, and [Graphviz](https://graphviz.org) for drawing DOT files.

## License

MIT. See [LICENSE](LICENSE).
