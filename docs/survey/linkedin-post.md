# LinkedIn post (draft)

Post it after this file is on `main`, so that the link to the results works. Attach
[`2026-12-cocoapods.png`](2026-12-cocoapods.png), which is `2026-12-cocoapods.svg` at 2x. LinkedIn
doesn't take SVG files.

Image description:

> Bar chart of 611 pods in 35 open-source iOS apps: 57% can move to Swift Package Manager now, 14% are abandoned, 13% wait for another pod, 7% are partial, 4% unknown, 3% have no Swift package and 2% are local.

The text:

---

Can iOS apps leave CocoaPods today? I checked 35 open-source ones.

CocoaPods' public registry became read-only on December 2. Your pods still install, but no pod can publish a fix there anymore.

So I took 35 open-source apps that still commit a Podfile.lock and ran the same check on each. Together they have 611 pods:

→ 57% can move to Swift Package Manager now
→ 13% have a Swift package, but a pod that can't move still needs them
→ 14% have no Swift package, and their repository is archived or hasn't changed in two years

In 7 of the 35 apps, every pod can move now.

There's no single big blocker. No pod that can't move is in more than two of the apps.

This is a small sample, not all iOS apps, and nobody built the apps with the new packages. The method, the limits and the result for every app are here:
https://github.com/ninikurshavishvili/depview/blob/main/docs/survey/2026-12-cocoapods.md

I made the check with depview, my free open-source tool. To try it on your app:

brew install ninikurshavishvili/tap/depview
depview migrate

https://github.com/ninikurshavishvili/depview

Which pod keeps your app on CocoaPods?

#iOSDev #Swift #CocoaPods
