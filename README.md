<p align="center">
  <img src="docs/images/health-sync.svg" width="100%" alt="Health Sync · Apple Health to Google Drive">
</p>

<p align="center">
  <strong>English</strong>　·　<a href="README.zh-CN.md">简体中文</a>　 · 　<a href="docs/setup.md">iPhone setup</a>　 · 　<a href="docs/format.md">JSON reference</a>　 · 　<a href="LICENSE">MIT</a>
</p>

**Health Sync** is a small iPhone app that exports the Apple Health records you choose to your Google Drive. Each day has two JSON files. Use the summary for a quick look at the week, then open the raw samples to investigate a particular day.

Your iPhone does the processing and talks directly to Drive. You control the Google account and the OAuth client. There is no Health Sync server to run.

<p align="center">
  <img src="docs/images/connect.png" width="31%" alt="Choose data and connect a Google account">
  <img src="docs/images/import.png" width="31%" alt="A first import with 248 of 365 days synced">
  <img src="docs/images/synced.png" width="31%" alt="A completed sync with zero days queued">
</p>

<p align="center"><sub>SwiftUI previews with synthetic data · iOS 18+ · English and Simplified Chinese</sub></p>

## What lands in Drive

```text
HealthExport/
├── README.md
├── daily/2026/2026-03-14.json       # Summary, totals and measurements by source
└── raw/2026-03/2026-03-14.json      # Samples, sleep stages and workout heart rates
```

- **Keep sources distinct.** Compare the sleep recorded by a watch and a ring without adding the same night twice. Sleep belongs to the wake-up day.
- **Start with a week.** The latest seven dates appear first. Keep the app open to import the past year, or pause and resume later. All available history is optional.
- **Update in place.** A late measurement can change a past day. Health Sync revisits affected dates and verifies both uploads before marking the day done.

See the [file format and examples](docs/format.md) for units, time zones and how to interpret missing values.

## Try it on a Mac

The simulator suite uses synthetic samples and stubbed Drive responses. It needs Xcode with an iOS Simulator, Python 3 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The first build downloads pinned Swift packages. You can run the tests without signing in to Google or configuring a signing team.

```sh
git clone https://github.com/Crun7/health-sync.git
cd health-sync
brew install xcodegen
make test
```

The default simulator is **iPhone 18 Pro**. For a different model, use `xcrun simctl list devices available` and run `make test SIMULATOR="iPhone 16 Pro"` with an installed name.

| Command | Purpose |
| --- | --- |
| `make project` | Generate the Xcode project and install the package lockfile |
| `make test` | Run the signing-script tests and the Swift simulator suite |
| `make lint` | Check Swift formatting, the app property list and entitlements |

## Run on your iPhone

**[Follow the setup guide →](docs/setup.md)**

This is a bring-your-own-credentials build. Create a HealthKit-enabled App ID and a matching Google iOS client, then use your existing Apple Development signing identity. The device helper verifies the profile, signed app, account configuration and target phone before installing.

After connecting, **Sync now** runs immediately. Returning to the app, an iOS background refresh or the **Sync Health Data** action in Shortcuts can also start a sync. Automatic runs normally skip the first 30 minutes after success. Background refresh is opportunistic and Health data can be unavailable while locked.

## Privacy and limits

- HealthKit access is read-only. The [26 supported types](HealthSync/Health/HealthTypes.swift) include sleep, heart rate, workouts and state of mind. Choose only the categories you want in Drive.
- Google Sign-In uses basic profile access and [`drive.file`](https://developers.google.com/workspace/drive/api/guides/api-specific-auth). Sign-in is checked against a locally configured account hash. The app checks ownership and sharing and stops on ambiguous destinations.
- The files contain **readable, sensitive JSON**, including source names and timestamps. Keep the folder private. The app adds no separate file encryption. Signing out leaves exported files in Drive.
- Missing fields mean no readable sample was found. A date marked `complete` has ended, but devices may still deliver data. This archive covers selected records and cannot restore an entire Health database.

Found a problem? Report the app version and steps to reproduce it with **synthetic data**. Keep exports, device identifiers, credentials and unredacted logs out of issues and pull requests.

## Inside the project

[HealthKit reader](HealthSync/Health/HealthKitReader.swift) → [Day builder](HealthSync/Build/DayBuilder.swift) → [Sync engine](HealthSync/Sync/SyncEngine.swift) → [Drive client](HealthSync/Drive/DriveRESTClient.swift)

Swift 6 and SwiftUI. [GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS) is the only direct Swift package dependency. See [Package.resolved](Config/Package.resolved) for pinned versions.

[MIT License](LICENSE) · © 2026 ywang
