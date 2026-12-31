# MyDay for iPhone

Native SwiftUI client for the same MyDay account and HTTPS API as the web dashboard. Minimum iOS 17. Includes Today, Events, Workouts, Journal, add, complete, delete, pull-to-refresh, and secure Keychain sign-in. No separate server, database, or app-specific API key is needed.

## Open on a Mac

Requires a Mac with a current Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). From the repository root:

```bash
cd iOS
xcodegen generate
open MyDayMobile.xcodeproj
```

In Xcode select the `MyDayMobile` scheme, choose your Apple development team in **Signing & Capabilities**, and run on an iPhone or simulator. The app expects `https://myday.srv1891388.hstgr.cloud` and asks for your **MyDay dashboard write token** on first launch. It verifies the token against the API before storing it in this device's Keychain. Do not use Claude's read-only token to add or edit entries. Do not commit either token.

The generated `.xcodeproj` is ignored; `project.yml`, the app source, and the local Swift package are versioned. If you change the project configuration, run `xcodegen generate` again. An Apple Developer account and Xcode signing are needed for TestFlight; this repository change alone does not publish an app.

## Verify the API layer without a Mac

```bash
swift test --package-path iOS/Core
```

The `MyDayCore` package builds and tests on Linux. SwiftUI, Keychain, iPhone simulator/device builds, signing, and TestFlight require macOS/Xcode and must still be validated there.
