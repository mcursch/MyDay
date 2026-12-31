# MyDay for iPhone

Native SwiftUI prototype (iOS 17+) with Today, Events, Workouts, Journal, add, complete, and delete. **The VPS MyDay database is the source of truth**: the phone uses the same authenticated HTTPS REST API as the web dashboard. On first launch, enter the MyDay dashboard **write token** (not Claude's read-only token). The token lives in iOS Keychain. Successful writes go to the VPS before the phone confirms them; the website shows them after refreshing. The phone caches the most recently fetched entries for offline **reading only**. It does not queue offline writes, so a failed save stays open for retry. The mobile list refreshes on launch, return to foreground, and pull-to-refresh; other clients are not live-pushed.

The earlier local-only prototype's `entries.json` remains untouched when upgrading, but its entries are **not automatically uploaded**. The synced cache uses a separate file. Do not delete the app if you need to preserve any local-only prototype data; import support can be added later.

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

### Cloud-build status

`.github/workflows/ios-build.yml` runs `swift test`, generates the Xcode project, and builds an **unsigned iOS Simulator app** on GitHub's macOS runner. This catches SwiftUI and project-generation failures, but it produces **no installable TestFlight build**. To distribute without a personal Mac, first create an iOS app record in App Store Connect for the bundle identifier in `project.yml`, then configure Apple distribution signing and App Store Connect upload credentials as encrypted GitHub Actions secrets (never commit or paste them into chat). A separate signed archive/upload workflow can then be added and verified. Finally, add yourself as an internal tester and install from TestFlight on your phone.

## Development and tests

The generated `.xcodeproj` is ignored; `project.yml`, app source, and the local Swift package are versioned. Regenerate after changing project settings. The `MyDayCore` package builds and tests on Linux:

```bash
swift test --package-path iOS/Core
```

The SwiftUI app itself still needs a real Xcode compile and iPhone test. The `MyDayCore` HTTP client is used by the app to read/write server entries; the local repository is only a read cache.
