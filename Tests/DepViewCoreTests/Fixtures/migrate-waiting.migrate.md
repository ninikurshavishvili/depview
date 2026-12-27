**MyApp: 2 of 9 pods can move to Swift Package Manager now. 5 more wait for other pods.**

| Status | Pod | Version | Details | Next step |
| --- | --- | --- | --- | --- |
| ? Unknown | `LegacyAnalytics` | 2.1.0 | Not in depview's list, and not checked online | Look for a Package.swift in its repository. |
| ? Unknown | `LegacyKit` | 1.4.0 | Not in depview's list, and not checked online | Look for a Package.swift in its repository. |
| » Waiting | `Charts` | 3.0.5 | waits for LegacyKit | Solve LegacyKit first. Then add github.com/danielgindi/Charts, product Charts, from 3.0.5. From 5.0.0 the pod and the product are called DGCharts. |
| » Waiting | `Firebase` | 10.18.0 | waits for LegacyAnalytics | Solve LegacyAnalytics first. Then add github.com/firebase/firebase-ios-sdk, product FirebaseCrashlytics, from 10.18.0. |
| » Waiting | `FirebaseCore` | 10.18.0 | waits for LegacyAnalytics | Solve LegacyAnalytics first. Nothing to add: it comes with Firebase. |
| » Waiting | `FirebaseCrashlytics` | 10.18.0 | waits for LegacyAnalytics | Solve LegacyAnalytics first. Nothing to add: it comes with Firebase. |
| » Waiting | `GoogleUtilities` | 7.12.0 | waits for LegacyAnalytics | Solve LegacyAnalytics first. Nothing to add: it comes with Firebase. |
| ✓ Ready | `Alamofire` | 5.8.1 | github.com/Alamofire/Alamofire, product Alamofire | Add github.com/Alamofire/Alamofire, product Alamofire, from 5.8.1. |
| ✓ Ready | `Moya` | 14.0.0 | github.com/Moya/Moya, product Moya | Add github.com/Moya/Moya, product Moya, from 14.0.0. |
