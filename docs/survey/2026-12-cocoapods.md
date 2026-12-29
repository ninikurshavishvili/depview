# Can open-source iOS apps leave CocoaPods? December 2026

<!-- Written by Scripts/survey/run.sh. Change the script, not this file. -->

35 open-source apps that still commit a `Podfile.lock`, checked with `depview migrate` 1.5.0 on 2026-12-29.
**These numbers are for this sample only.** They don't describe iOS apps in general.

## Results

- 351 of 611 pods (57%) can move to Swift Package Manager now. The same pod in two apps counts twice; there are 358 different pods.
- In 7 of 35 apps, every pod can move now.
- In the middle app, 62% of the pods can move now.

![Bar chart of the pods by status: Can move now 57%, Abandoned 14%, Waiting 13%, Partial 7%, Unknown 4%, No SwiftPM 3%, Local 2%](2026-12-cocoapods.svg)

| Status | Pods | Share |
| --- | ---: | ---: |
| Can move now | 351 | 57% |
| Waiting | 81 | 13% |
| Partial | 42 | 7% |
| Local | 11 | 2% |
| No SwiftPM | 19 | 3% |
| Abandoned | 84 | 14% |
| Unknown | 23 | 4% |

The [README](../../README.md#migrate) says what each status means.

### What stands in the way

Pods that can't move yet in more than one app, at most 15. "Pods it holds back" counts, over all the apps, the pods that have a Swift package but wait for this one.

| Pod | Apps | Pods it holds back | Status |
| --- | ---: | ---: | ---: |
| `R.swift` | 2 | 2 | Unknown |
| `DropDown` | 2 | 0 | Partial |
| `DZNEmptyDataSet` | 2 | 0 | Partial |
| `FXBlurView` | 2 | 0 | Abandoned |
| `GCDWebServer` | 2 | 0 | Abandoned |
| `IQKeyboardManager` | 2 | 0 | Partial |
| `Masonry` | 2 | 0 | Abandoned |
| `MobileVLCKit` | 2 | 0 | Unknown |
| `ObjectiveDropboxOfficial` | 2 | 0 | No SwiftPM |
| `ReactiveObjC` | 2 | 0 | Abandoned |
| `SDWebImage` | 2 | 0 | Partial |
| `TTTAttributedLabel` | 2 | 0 | Abandoned |
| `YYText` | 2 | 0 | Abandoned |

### Every app

"Can't yet" is every pod that can't move now and isn't Waiting.

| App | Pods | Can move now | Share | Waiting | Can't yet |
| --- | ---: | ---: | ---: | ---: | ---: |
| [aaronpk/Overland-iOS](https://github.com/aaronpk/Overland-iOS/blob/230fe5e96a7601c2ae6219e9c516fd1b3da72d6a/Podfile.lock) | 1 | 1 | 100% | 0 | 0 |
| [altstoreio/AltStore](https://github.com/altstoreio/AltStore/blob/56854e66fef2eac32dad88dcbad1dc131d430e60/Podfile.lock) | 2 | 1 | 50% | 0 | 1 |
| [asuc-octo/berkeley-mobile-ios](https://github.com/asuc-octo/berkeley-mobile-ios/blob/95de8b515fd64183bcd24f67c45f2651f05430ad/Podfile.lock) | 29 | 29 | 100% | 0 | 0 |
| [bither/bither-ios](https://github.com/bither/bither-ios/blob/b929ea4737c275bcfb5313f570ea5dab6dba8f26/Podfile.lock) | 10 | 2 | 20% | 2 | 6 |
| [cinderella-project/iMast](https://github.com/cinderella-project/iMast/blob/761bd2b7d0882f4b6489a2646af8a12db7f0f854/Podfile.lock) | 8 | 6 | 75% | 0 | 2 |
| [davidsansome/tsurukame](https://github.com/davidsansome/tsurukame/blob/c73658293991e6c56e00ec699e95f0736d7968a1/ios/Podfile.lock) | 5 | 4 | 80% | 0 | 1 |
| [deltachat/deltachat-ios](https://github.com/deltachat/deltachat-ios/blob/051189a4d5526da2ac869df40b30cd866fdb3ed5/Podfile.lock) | 13 | 11 | 85% | 0 | 2 |
| [element-hq/element-ios](https://github.com/element-hq/element-ios/blob/ca8d257de5446e1c05f177d5af8bac6551dd10ec/Podfile.lock) | 38 | 22 | 58% | 6 | 10 |
| [ExistOrLive/GithubClient](https://github.com/ExistOrLive/GithubClient/blob/7969212a8b6c938f93391d6e37666cc2c4a4c207/ZLGitHubClient/Podfile.lock) | 50 | 7 | 14% | 31 | 12 |
| [Finb/Bark](https://github.com/Finb/Bark/blob/e050be4b4a8efdabaefdc74c48152f262be585ca/Podfile.lock) | 30 | 28 | 93% | 0 | 2 |
| [Finb/V2ex-Swift](https://github.com/Finb/V2ex-Swift/blob/961abaf290a6bea7c32d006f05d255b79d105042/Podfile.lock) | 19 | 11 | 58% | 0 | 8 |
| [Fonta1n3/FullyNoded](https://github.com/Fonta1n3/FullyNoded/blob/cf6cfb7dc30f17e4edcc05f09c61556d718f43bf/Podfile.lock) | 1 | 1 | 100% | 0 | 0 |
| [herzbube/littlego](https://github.com/herzbube/littlego/blob/8e2a7b80ec900e437673e37b5ede4655f079ffc9/Podfile.lock) | 15 | 14 | 93% | 0 | 1 |
| [HuChengzhen/SwiftFastPass](https://github.com/HuChengzhen/SwiftFastPass/blob/6a97f632fa1d976ca6cfc5b72f34274ac948bee6/Podfile.lock) | 3 | 3 | 100% | 0 | 0 |
| [ifrotz/iosfrotz](https://github.com/ifrotz/iosfrotz/blob/1da54856be3944cc5f1d7fd9cce19428ecb09594/Podfile.lock) | 1 | 0 | 0% | 0 | 1 |
| [inaturalist/INaturalistIOS](https://github.com/inaturalist/INaturalistIOS/blob/2f12912c0715823ba0bb2a440ac8dcab9f70b3fa/Podfile.lock) | 55 | 23 | 42% | 0 | 32 |
| [jonzey231/AerioTV](https://github.com/jonzey231/AerioTV/blob/0b82d855faa722e8dea5b35ce196954a9338abea/Podfile.lock) | 2 | 0 | 0% | 1 | 1 |
| [khoren93/SwiftHub](https://github.com/khoren93/SwiftHub/blob/5f44f535db8768a930d8703eb67dfec2ae37edf3/Podfile.lock) | 60 | 60 | 100% | 0 | 0 |
| [leisurehuang/Leplayer](https://github.com/leisurehuang/Leplayer/blob/97ff55cf9792484f401087f196f85523d7f49d9c/Podfile.lock) | 1 | 1 | 100% | 0 | 0 |
| [lionheart/Pushpin](https://github.com/lionheart/Pushpin/blob/6947a88276f8fc208b4adbb91d832d1d4ce076f0/Podfile.lock) | 22 | 1 | 5% | 1 | 20 |
| [loopandlearn/LoopFollow](https://github.com/loopandlearn/LoopFollow/blob/a25a6b45938c98f479117a37873829893358856a/Podfile.lock) | 1 | 0 | 0% | 0 | 1 |
| [Mininglamp-OSS/octo-ios](https://github.com/Mininglamp-OSS/octo-ios/blob/45c4224b174a0716054430fc5b0c403a41e03ca7/Podfile.lock) | 48 | 2 | 4% | 23 | 23 |
| [mjehrhart/viewu](https://github.com/mjehrhart/viewu/blob/db043958f89e662ea9fa97128652aa313d0354a3/Podfile.lock) | 4 | 3 | 75% | 0 | 1 |
| [monal-im/Monal](https://github.com/monal-im/Monal/blob/34a3f482dac11dbf926a92b73fa2af02a64982c6/Monal/Podfile.lock) | 3 | 2 | 67% | 0 | 1 |
| [Netfilter-Com/PopulationClock](https://github.com/Netfilter-Com/PopulationClock/blob/0e8e4b60f56a4bd61c371e081a9c9365bf1f9c8a/Podfile.lock) | 1 | 0 | 0% | 0 | 1 |
| [netless-io/flat-iOS](https://github.com/netless-io/flat-iOS/blob/18fe31c0c765c9ecf6dfe7d17e9dfd5122a51dce/Podfile.lock) | 30 | 21 | 70% | 3 | 6 |
| [Panway/PandaNote](https://github.com/Panway/PandaNote/blob/179fc1205c51e6d710d3bfe62ccd92586fdbf1f5/Podfile.lock) | 30 | 18 | 60% | 1 | 11 |
| [Psiphon-Inc/psiphon-ios-vpn](https://github.com/Psiphon-Inc/psiphon-ios-vpn/blob/4ededcfdd6dcd1dbb0bcb4db97154435be2e1138/Podfile.lock) | 6 | 3 | 50% | 0 | 3 |
| [rileytestut/Delta](https://github.com/rileytestut/Delta/blob/5331b81c593d3fed20acfaea4d4465c993c60f71/Podfile.lock) | 12 | 1 | 8% | 5 | 6 |
| [soramitsu/fearless-iOS](https://github.com/soramitsu/fearless-iOS/blob/9bc4757df219589202809a6afd86603279e46229/Podfile.lock) | 15 | 8 | 53% | 1 | 6 |
| [tinode/ios](https://github.com/tinode/ios/blob/a4db1251549c40b7aa4f269cd79234eb4c07baff/Podfile.lock) | 23 | 21 | 91% | 0 | 2 |
| [trientran/oriental-herb-lens](https://github.com/trientran/oriental-herb-lens/blob/ee637101dd229ef1c44c76c676b72c7b082a136f/iosApp/Podfile.lock) | 45 | 27 | 60% | 5 | 13 |
| [videolan/vlc-ios](https://github.com/videolan/vlc-ios/blob/b4dd91940485d789c6c036c8f70067653d5b2bdd/Podfile.lock) | 15 | 10 | 67% | 1 | 4 |
| [vinhnx/Clendar](https://github.com/vinhnx/Clendar/blob/56128a0eebb8d41078590060283591f5bc1e84c1/Podfile.lock) | 8 | 5 | 62% | 1 | 2 |
| [walktalkmeditate/pilgrim-ios](https://github.com/walktalkmeditate/pilgrim-ios/blob/22fd7d5c0b2c1e6bb69f82d65c1dec436d1db4a3/Podfile.lock) | 5 | 5 | 100% | 0 | 0 |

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
