# MyDay for iPhone

Native SwiftUI prototype (iOS 17+) with Today, Events, Workouts, Journal, add, complete, delete, and on-device JSON storage. **No login, MyDay server, or network connection is needed.** Entries are in this app's private Application Support directory and do **not** sync with the web dashboard or Claude. Deleting the app can delete its entries; don't treat this first local-only version as a backed-up source of truth.

## Fastest path: run on your iPhone from a Mac

Install a current Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Clone/pull `mcursch/MyDay` on the Mac, then:

```bash
cd MyDay/iOS
xcodegen generate
open MyDayMobile.xcodeproj
```

In Xcode, select `MyDayMobile` → **Signing & Capabilities** → your Apple developer team. If the bundle identifier is already taken on that team, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to a unique identifier and regenerate. Connect and trust the iPhone, select it as the run destination, then press **Run**. Enable Developer Mode on the phone if iOS prompts. This is the quickest personal test and does not need TestFlight or App Store Connect setup.

## TestFlight route (install remotely on the phone)

After the device build works in Xcode:

1. Create the app record in App Store Connect with the **same bundle identifier** as `project.yml` and the iOS platform.
2. In Xcode choose a generic iOS device destination, **Product → Archive**, then in Organizer **Distribute App → App Store Connect → Upload** with your team signing. Increase `CURRENT_PROJECT_VERSION` in `project.yml` and regenerate for each later upload.
3. In App Store Connect → your app → **TestFlight**, create an internal testing group, add yourself as an App Store Connect user/tester, and assign the uploaded build. Complete any compliance questions shown for the build.
4. Install Apple's **TestFlight** app on the iPhone, accept the invitation, and install MyDay.

Your paid Apple Developer membership allows this path, but a Mac/Xcode build and signing step (or a configured macOS cloud build) is still required. The Linux Hermes host cannot build/sign an iOS app or upload a TestFlight build on its own. No signing credentials or API keys belong in this repository or chat.

## Development and tests

The generated `.xcodeproj` is ignored; `project.yml`, app source, and the local Swift package are versioned. Regenerate after changing project settings. The `MyDayCore` package builds and tests on Linux:

```bash
swift test --package-path iOS/Core
```

The SwiftUI app itself still needs a real Xcode compile and iPhone test. The HTTP client remains in `MyDayCore` for a later optional sync mode; the current app uses only local storage.
