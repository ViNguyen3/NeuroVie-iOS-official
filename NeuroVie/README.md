# NeuroVie iOS — Phase 1 source batch

A clean SwiftUI foundation, not an Xcode project and not a finished migration. No Android or old iOS files are changed. No redesign, no backend changes, no credentials included. Proposed baseline iOS 17+ (the source uses APIs available on iOS 16+); choose your actual target in Xcode.

## Install
1. Create an iOS App in Xcode: product NeuroVie, interface SwiftUI, language Swift, storage None if offered, and the existing iOS bundle identifier if still appropriate (previously io.neurovie.NeuroVie). Keep old proof of concept separately. Do not delete the old Firebase iOS registration.
2. Delete the generated ContentView.swift and NeuroVieApp.swift from the NEW project only. Copy the contents of the provided NeuroVie folder into the new app's source folder. Merge, do not replace Assets.xcassets or the Xcode project. Include all eight Swift files in the NeuroVie target; for synchronized folders Xcode generally does this automatically, otherwise use Add Files and target membership. There must be exactly one @main.
3. Xcode > File > Add Package Dependencies: https://github.com/firebase/firebase-ios-sdk. Add FirebaseCore and FirebaseAuth products to the app target. The current SDK version and target compatibility must be resolved by Xcode; this batch does not pin a version.
4. In the existing Firebase project's settings, download the iOS GoogleService-Info.plist matching the chosen bundle ID, and add it to the application target. Do not use the Android google-services.json. Do not add admin credentials or AI keys. If omitted, the app shows a configuration-missing screen instead of intentionally configuring Firebase.
5. Select the iPhone or simulator, build/run (Cmd+R). Configure signing/team as required. A fresh install normally shows the login placeholder. In Debug, tap Open UI preview (debug only). Tap Menu > Test three-page browser (debug), swipe through Library, MainPage, CreatorMarket. Go back and test Notes, Calendar, Chat, Voice; these are clearly marked placeholders. No login bypass exists in Release; preview does not authenticate or access Firestore.

## Mapping and limitations
- NeuroVieApp.kt -> NeuroVieApp.swift + AppState.swift: Firebase startup/auth only. Memory lifecycle, DebouncedSaver, cache warming intentionally pending actual memory sources.
- LaunchActivity.kt -> Views/LaunchView.swift + model/AvatarLaunchArguments.swift: auth routing only. Selected-avatar restoration pending actual AvatarProfile.kt. No 300 ms arbitrary delay. No fake avatar or user.
- KotlinMain.kt -> Views/KotlinMain.swift + Views/NavigatorBarView.swift: control routing and shell only; `test.xml`, renderer and conversation code missing. The five controls mirror navigator_bar.xml with SF Symbols, not final visual fidelity. Chat button matches actual alarmButton handler.
- MainHostActivity.kt / MainPagerAdapter.kt -> Views/MainHostView.swift / adapter/MainPagerAdapter.swift: horizontal order and initial page preserved. Android-specific edge exclusions, offscreen retention, custom motion transformer, and real overlay navigation not ported yet.
- MainPageFragment.kt -> placeholder in MainHostView. Firestore fetch, two-column UI, local model path hydration, upload/menu/overview pending. MainActivity.kt usage must be checked before retiring it.
- Actual startup layout and logo, authentication UI, current theme assets, menu contents, and active layouts not fully supplied. No source asset or backend schema guessed.
- AndroidManifest.xml -> Xcode signing/capabilities/Info settings as corresponding features are implemented. No unnecessary microphone permission prompt yet.

## Validation
Swift parser syntax check only in Linux (no Xcode, iOS SDK, Firebase package build, or physical device testing here). Build on Mac and share first error or successful screenshot. This is an internal development scaffold, not release-ready.
