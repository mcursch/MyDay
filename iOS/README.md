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

### Cloud-build status and next steps

`.github/workflows/ios-build.yml` runs Swift tests and an **unsigned iOS Simulator build** on GitHub macOS. `.github/workflows/ios-testflight.yml` validates an unsigned iOS **archive** on macOS 26 on push, including its bundle identifier and required iPhone/iPad orientation arrays. A manual dispatch makes an unsigned archive and then asks Xcode to cloud-sign it **during export** and upload it; it is not verified until a signed upload succeeds and App Store Connect processes the build. An unsigned archive is not installable on a phone.

After registering the explicit bundle ID `com.mcursch.MyDayMobile` and creating its iOS app record in App Store Connect:

1. In **App Store Connect → Users and Access → Integrations → App Store Connect API**, have the Account Holder request API access if needed. Create a **dedicated team API key** with the necessary permission for Xcode-managed distribution signing (Admin is the straightforward option). Record its Key ID and Issuer ID and download its `.p8` private key once. This key can administer more than this app: limit repository write access, protect the GitHub environment if appropriate, and revoke it if compromised.
2. Find your Apple Developer **Team ID** in your Apple Developer account Membership details.
3. In **GitHub → mcursch/MyDay → Settings → Environments**, create an environment named exactly `testflight`. Add these **environment secrets**, not repository files or chat messages:
   - `APPLE_TEAM_ID`: your ten-character Team ID.
   - `ASC_KEY_ID`: the API key's ten-character Key ID.
   - `ASC_ISSUER_ID`: its UUID Issuer ID.
   - `ASC_PRIVATE_KEY`: the **entire contents** of the downloaded `.p8` file, including the BEGIN/END PRIVATE KEY lines.
4. In **GitHub → Actions → iOS TestFlight → Run workflow**, select `main` and run. The first job creates an unsigned iOS archive; the second checks that the API key can see this app (`HTTP 200`, one matching record), then repeats the archive and asks Xcode to cloud-sign and upload it at export. The check prints only HTTP status and Apple error code/title, never the key or bearer token. A push never starts an upload. If the Apple team does not allow cloud-managed signing with that key, the workflow will fail and needs a distribution certificate and provisioning-profile fallback; never assume the upload succeeded merely because it was requested.
5. Confirm the uploaded build appears and finishes processing under **App Store Connect → MyDay → TestFlight**, complete any requested compliance details, and assign the build to an **internal testing group** containing your App Store Connect user. Install TestFlight on the iPhone, accept the invite, install MyDay, and enter the dashboard **write token** in the app. Never use the Claude read-only token.

No App Store Connect API key, private key, signing certificate, or MyDay write token belongs in source control or chat. The GitHub Actions runner is temporary; the workflow writes the `.p8` only to its temporary workspace with restricted permissions.

## Development and tests

The generated `.xcodeproj` is ignored; `project.yml`, app source, and the local Swift package are versioned. Regenerate after changing project settings. The `MyDayCore` package builds and tests on Linux:

```bash
swift test --package-path iOS/Core
```

The SwiftUI app itself still needs a real Xcode compile and iPhone test. The `MyDayCore` HTTP client is used by the app to read/write server entries; the local repository is only a read cache.
