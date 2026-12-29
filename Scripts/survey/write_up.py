"""Turns the reports run.sh collected into results.json, the write-up and its chart.

Usage: write_up.py <folder with apps.tsv and reports/> <folder for the results> <depview's version>
"""
import collections
import datetime
import json
import pathlib
import statistics
import sys

NAMES = {"now": "Can move now", "waiting": "Waiting", "partial": "Partial", "local": "Local",
         "no-swiftpm": "No SwiftPM", "abandoned": "Abandoned", "unknown": "Unknown"}
# For the chart, which people also see without the README.
MEANINGS = {"now": "has a Swift package, and nothing is in the way",
            "waiting": "has a Swift package, but a pod that can't move needs it",
            "partial": "only after a major update, on a branch, or in part",
            "local": "the app's own code, in its repository",
            "no-swiftpm": "no Swift package yet",
            "abandoned": "no Swift package, and archived or unchanged for 2 years",
            "unknown": "depview couldn't tell"}


def group(pod):
    """The pod's group in depview's report. In the JSON a waiting pod is `ready` too."""
    if pod["status"] != "ready":
        return pod["status"]
    return "waiting" if pod["waitsFor"] else "now"


def percent(part, whole):
    return f"{100 * part / whole:.0f}%" if whole else "—"


def table(header, rows):
    # The first column is text, the others are numbers.
    lines = [header, ["---"] + ["---:"] * (len(header) - 1)] + rows
    return "\n".join("| " + " | ".join(str(cell) for cell in line) + " |" for line in lines)


def chart(counts, apps, version, today):
    """One bar for each status, the longest first. It has its own background, so it also reads in dark mode."""
    whole = sum(counts.values())
    order = sorted(NAMES, key=lambda key: -counts[key])
    bars = []
    for row, key in enumerate(order):
        top = 268 + 118 * row
        width = max(860 * counts[key] / counts[order[0]], 4)
        # Round at the end, square where the bar starts.
        bars.append(f"""<text x="70" y="{top}" class="name">{NAMES[key]}<tspan class="quiet" dx="14">{MEANINGS[key]}</tspan></text>
<path d="M70 {top + 18}h{width - 4:.1f}a4 4 0 0 1 4 4v28a4 4 0 0 1 -4 4h-{width - 4:.1f}z" fill="{"#257de0" if key == "now" else "#a3a3a3"}"/>
<text x="{70 + width + 16:.1f}" y="{top + 47}" class="value">{percent(counts[key], whole)}</text>""")
    title = f"{percent(counts['now'], whole)} of the pods in {apps} open-source iOS apps can move to Swift Package Manager now"
    first, second = title.split(" can ")
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 1200" width="1200" height="1200" role="img" aria-label="{title}">
<!-- Written by Scripts/survey/run.sh. Change the script, not this file. -->
<style>
text {{ font-family: -apple-system, system-ui, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; fill: #191919; }}
.title {{ font-size: 48px; font-weight: 700; }}
.name {{ font-size: 30px; font-weight: 600; }}
.value {{ font-size: 32px; font-weight: 600; }}
.quiet {{ font-size: 25px; font-weight: 400; fill: #666666; }}
</style>
<rect width="1200" height="1200" fill="#ffffff"/>
<text x="70" y="105" class="title">{first}</text>
<text x="70" y="165" class="title">can {second}</text>
{chr(10).join(bars)}
<text x="70" y="1112" class="quiet">{whole} pods in {apps} apps that still commit a Podfile.lock. This sample only, not all iOS apps.</text>
<text x="70" y="1148" class="quiet">Made with depview migrate {version} on {today}.</text>
</svg>
"""


def main(work, output, version):
    apps = []
    for number, line in enumerate((work / "apps.tsv").read_text().splitlines(), 1):
        name, commit, lock = line.split("\t")
        report = json.loads((work / "reports" / f"{number:03}.json").read_text())
        apps.append({"repository": name, "commit": commit, "podfileLock": lock, "pods": report["pods"]})

    # A pod that couldn't be checked says nothing about the pod, so it can't be in the results.
    failed = sorted({f'{pod["pod"]}: {pod["reason"]}' for app in apps for pod in app["pods"]
                     if pod["reason"].startswith("Couldn't check it")})
    if failed:
        print(f"{len(failed)} pods couldn't be checked, so nothing was written:", *failed, sep="\n  ", file=sys.stderr)
        sys.exit("Hint: Set GITHUB_TOKEN, or run this again in an hour. depview keeps the answers it has.")

    today = datetime.date.today()
    every = [(app["repository"], pod) for app in apps for pod in app["pods"]]
    counts = collections.Counter(group(pod) for _, pod in every)
    shares = [sum(group(pod) == "now" for pod in app["pods"]) / len(app["pods"]) for app in apps if app["pods"]]
    done = sum(share == 1 for share in shares)
    names = {pod["pod"] for _, pod in every}

    # What stands in the way, by the number of apps. Local pods are the app's own code.
    stuck = collections.defaultdict(lambda: {"apps": set(), "groups": set(), "holds": 0})
    for app in apps:
        for pod in app["pods"]:
            if pod["status"] not in ("ready", "local"):
                entry = stuck[pod["pod"]]
                entry["apps"].add(app["repository"])
                entry["groups"].add(NAMES[pod["status"]])
                entry["holds"] += sum(pod["pod"] in other["waitsFor"] for other in app["pods"])
    top = [(name, entry) for name, entry in sorted(
        stuck.items(), key=lambda item: (-len(item[1]["apps"]), -item[1]["holds"], item[0].lower()))
        if len(entry["apps"]) > 1][:15]

    rows = []
    for app in sorted(apps, key=lambda app: app["repository"].lower()):
        mine = collections.Counter(group(pod) for pod in app["pods"])
        total = len(app["pods"])
        link = f'[{app["repository"]}](https://github.com/{app["repository"]}/blob/{app["commit"]}/{app["podfileLock"].replace(" ", "%20")})'
        rows.append([link, total, mine["now"], percent(mine["now"], total), mine["waiting"],
                     total - mine["now"] - mine["waiting"]])

    blockers = table(["Pod", "Apps", "Pods it holds back", "Status"],
                     [[f"`{name}`", len(entry["apps"]), entry["holds"], ", ".join(sorted(entry["groups"]))]
                      for name, entry in top]) if top else "No pod stands in the way in more than one app."
    summary = "Bar chart of the pods by status: " + ", ".join(
        f"{NAMES[key]} {percent(counts[key], len(every))}" for key in sorted(NAMES, key=lambda key: -counts[key]))
    text = f"""# Can open-source iOS apps leave CocoaPods? {today:%B %Y}

<!-- Written by Scripts/survey/run.sh. Change the script, not this file. -->

{len(apps)} open-source apps that still commit a `Podfile.lock`, checked with `depview migrate` {version} on {today}.
**These numbers are for this sample only.** They don't describe iOS apps in general.

## Results

- {counts["now"]} of {len(every)} pods ({percent(counts["now"], len(every))}) can move to Swift Package Manager now. The same pod in two apps counts twice; there are {len(names)} different pods.
- In {done} of {len(apps)} apps, every pod can move now.
- In the middle app, {statistics.median(shares):.0%} of the pods can move now.

![{summary}]({today:%Y-%m}-cocoapods.svg)

{table(["Status", "Pods", "Share"], [[NAMES[key], counts[key], percent(counts[key], len(every))] for key in NAMES])}

The [README](../../README.md#migrate) says what each status means.

### What stands in the way

Pods that can't move yet in more than one app, at most 15. "Pods it holds back" counts, over all the apps, the pods that have a Swift package but wait for this one.

{blockers}

### Every app

"Can't yet" is every pod that can't move now and isn't Waiting.

{table(["App", "Pods", "Can move now", "Share", "Waiting", "Can't yet"], rows)}

## Method

1. The apps are in [`repos.txt`](../../Scripts/survey/repos.txt), each pinned to a commit. The file says where they come from, the rules they had to meet and which were left out by hand.
2. [`run.sh`](../../Scripts/survey/run.sh) gets each app's `Podfile.lock` at that commit and runs `depview migrate --json` on it.
3. depview uses its own list of pods with a Swift package, and looks the others up in CocoaPods' public specs and on GitHub.
4. The script writes nothing if a pod couldn't be checked, for example because of GitHub's rate limit.

[`results.json`](results.json) has every pod of every app, with its status and the reason.

## Limitations

- The sample is small and isn't random: open-source apps from one catalogue and one search on GitHub. Apps that already left CocoaPods aren't in it, and neither are apps that don't commit their `Podfile.lock`.
- React Native and Flutter apps are left out.
- "Can move now" means there's a Swift package for the pod at its locked version or later, and no pod that stays in CocoaPods needs it. Nobody built the apps with those packages.
- "Unknown" isn't "no": depview couldn't tell, for example because the pod isn't on GitHub.
- The commits are pinned, but the pods aren't: a pod can get a Swift package later, so a new run can give other numbers.
"""
    output.mkdir(parents=True, exist_ok=True)
    results = {"date": str(today), "depview": version, "apps": apps}
    (output / "results.json").write_text(json.dumps(results, indent=2, ensure_ascii=False) + "\n")
    page = output / f"{today:%Y-%m}-cocoapods.md"
    page.write_text(text)
    page.with_suffix(".svg").write_text(chart(counts, len(apps), version, today))
    print(f"Wrote {page}, its chart and {output / 'results.json'}")


main(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3])
