# MyDay for iPhone

Native SwiftUI prototype (iOS 17+) with Today, Events, Workouts, Journal, and Finance (expenses): add, complete, and delete, plus editing for expenses. Settings opens from the gear on Today. **The VPS MyDay database is the source of truth**: the phone uses the same authenticated HTTPS REST API as the web dashboard. On first launch, create the account (or sign in, once it exists). An iPhone that still holds the original write token offers this on Today and uses that token as the setup code. Only the session token is kept, in iOS Keychain. Successful writes go to the VPS before the phone confirms them; the website shows them after refreshing. The phone caches the most recently fetched entries for offline **reading only**. It does not queue offline writes, so a failed save stays open for retry. The mobile list refreshes on launch, return to foreground, and pull-to-refresh; other clients are not live-pushed.

The earlier local-only prototype's `entries.json` remains untouched when upgrading, but its entries are **not automatically uploaded**. The synced cache uses a separate file. Do not delete the app if you need to preserve any local-only prototype data; import support can be added later.

## Fastest path: run on your iPhone from a Mac

Install a current Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Clone/pull `mcursch/MyDay` on the Mac, then:

```bash
cd MyDay/iOS
xcodegen generate
open MyDayMobile.xcodeproj
```

In Xcode, select `MyDayMobile` → **Signing & Capabilities** → your Apple developer team. If the bundle identifier is already taken on that team, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to a unique identifier and regenerate. Connect and trust the iPhone, select it as the run destination, then press **Run**. Enable Developer Mode on the phone if iOS prompts. This is the quickest personal test and does not need TestFlight or App Store Connect setup.

## Home Screen widget

Today opens with the same scene as the website (`App/SceneView.swift`; keep it in step with `MyDay/src/components/Scene.tsx`), then habits and the water glass, which share `/api/v1/habits` with the website. `App/Look.swift` holds the scene colors, the `CozyList` and `CozyForm` wrappers every screen uses, and the bundled Instrument Serif font (SIL Open Font License, in `App/Fonts`).

Debug builds accept `-demo YES` to run on made-up data with no server, plus `-tab events`, `-scene dusk`, or `-scene auto -clock 18`. `UITests/` uses this on every branch build to walk through the app and take screenshots.

`Widget/` is a WidgetKit extension (iOS 18+) with four quarters: this month's spending, today, upcoming events (including synced calendar events), and a live clock. After each sync the app writes a small snapshot to a Keychain group shared with the widget and reloads it. The widget never contacts the server or sees the session token, so changes made on the website appear after the app is next opened. Xcode registers its identifier, `com.mcursch.MyDayMobile.Widget`, when it signs the export.

## TestFlight route (install remotely on the phone)

After the device build works in Xcode:

1. Create the app record in App Store Connect with the **same bundle identifier** as `project.yml` and the iOS platform.
2. In Xcode choose a generic iOS device destination, **Product → Archive**, then in Organizer **Distribute App → App Store Connect → Upload** with your team signing. Increase `CURRENT_PROJECT_VERSION` in `project.yml` and regenerate for each later upload.
3. In App Store Connect → your app → **TestFlight**, create an internal testing group, add yourself as an App Store Connect user/tester, and assign the uploaded build. Complete any compliance questions shown for the build.
4. Install Apple's **TestFlight** app on the iPhone, accept the invitation, and install MyDay.

Your paid Apple Developer membership allows this path, but a Mac/Xcode build and signing step (or a configured macOS cloud build) is still required. The Linux Hermes host cannot build/sign an iOS app or upload a TestFlight build on its own. No signing credentials or API keys belong in this repository or chat.

### Cloud-build status and next steps

Pushes to a non-`main` branch that change iOS source or build settings run `.github/workflows/ios-build.yml`: Swift tests and an **unsigned iOS Simulator build** on GitHub macOS, without Apple secrets. Test locally and review this check before merging. A push to `main` that changes iOS source/build settings or the TestFlight workflow automatically runs `.github/workflows/ios-testflight.yml`: validates an unsigned iOS **archive** on macOS 26 (including its bundle identifier and iPhone/iPad orientation arrays), then uses the `testflight` environment to cloud-sign **during export** and upload to App Store Connect. Non-iOS-only changes do not trigger an iPhone upload. Manual **Run workflow** on `main` remains available to retry or create a new build. GitHub success does not prove Apple has finished processing or the build is installed on a device.

After registering the explicit bundle ID `com.mcursch.MyDayMobile` and creating its iOS app record in App Store Connect:

1. In **App Store Connect → Users and Access → Integrations → App Store Connect API**, have the Account Holder request API access if needed. Create a **dedicated team API key** with the necessary permission for Xcode-managed distribution signing (Admin is the straightforward option). Record its Key ID and Issuer ID and download its `.p8` private key once. This key can administer more than this app: limit repository write access, protect the GitHub environment if appropriate, and revoke it if compromised.
2. Find your Apple Developer **Team ID** in your Apple Developer account Membership details.
3. In **GitHub → mcursch/MyDay → Settings → Environments**, create an environment named exactly `testflight`. Add these **environment secrets**, not repository files or chat messages:
   - `APPLE_TEAM_ID`: your ten-character Team ID.
   - `ASC_KEY_ID`: the API key's ten-character Key ID.
   - `ASC_ISSUER_ID`: its UUID Issuer ID.
   - `ASC_PRIVATE_KEY`: the **entire contents** of the downloaded `.p8` file, including the BEGIN/END PRIVATE KEY lines.
4. After an iOS merge to `main` (or a manual **GitHub → Actions → iOS TestFlight → Run workflow** on `main`), the first job creates an unsigned iOS archive; the second checks that the API key can see this app (`HTTP 200`, one matching record), then repeats the archive and asks Xcode to cloud-sign and upload it at export. The check prints only HTTP status and Apple error code/title, never the key or bearer token. If the Apple team does not allow cloud-managed signing with that key, the workflow will fail and needs a distribution certificate and provisioning-profile fallback; never assume the upload succeeded merely because it was requested.
5. Confirm the uploaded build appears and finishes processing under **App Store Connect → MyDay → TestFlight**, complete any requested compliance details, and assign the build to an **internal testing group** containing your App Store Connect user. Enable **automatic distribution** on that group if you want subsequent uploads delivered without manually adding each build. Enable **Automatic Updates** for MyDay in TestFlight on the iPhone if you want those builds installed automatically. On first launch, sign in with your MyDay account.

The visible app version is `MARKETING_VERSION` in `iOS/project.yml` (currently `0.1.0`); bump it for a named release. The signed workflow overrides `CURRENT_PROJECT_VERSION` with the unique GitHub run number and attempt for each upload. You do **not** need to change that build number manually for CI releases. A GitHub merge is not a live update to an already-installed native binary; TestFlight must process and distribute the uploaded build first.

No App Store Connect API key, private key, signing certificate, or MyDay write token belongs in source control or chat. The GitHub Actions runner is temporary; the workflow writes the `.p8` only to its temporary workspace with restricted permissions.

## Development and tests

The generated `.xcodeproj` is ignored; `project.yml`, app source, and the local Swift package are versioned. Regenerate after changing project settings. The `MyDayCore` package builds and tests on Linux:

```bash
swift test --package-path iOS/Core
```

The SwiftUI app itself still needs a real Xcode compile and iPhone test. The `MyDayCore` HTTP client is used by the app to read/write server entries; the local repository is only a read cache.
