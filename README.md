# DeliveryStat

Native SwiftUI iPhone app for tracking delivery shifts on a live map. The entire
interface is Hungarian, distances are shown in **km**, and money in **Ft**.

The app opens directly on the GPS map. Start a shift, drive, and mark pickups and
drop-offs with the two glass pin buttons. Everything is recorded locally, and a
Live Activity lets you see the running shift and mark orders from the Lock Screen
and Dynamic Island.

## What works

- **Live map first** — real, interactive MapKit map with the current position,
  recorded route polyline, start flag, district borders with district-name
  labels at mid zoom, and clickable order pins. Zoom in/out, recenter, and lock
  the map to north. Zooming in also shows house numbers (supplemented by
  OpenStreetMap/Overpass data where Apple lacks them) and one-way arrows.
- **Shift tracking** — start/stop a shift, live **HH:MM:SS** timer, distance,
  drop count and earnings. GPS keeps recording in the background while a shift
  is active.
- **Pickup / drop-off pins** — amber for `Rendelés felvétele`, lime for
  `Rendelés leadása`. Each pin stores its coordinate, timestamp and an optional
  place name: restaurant name for pickups, handover place for drop-offs.
  Tapping a pin shows the resolved road/house number, the exact location and
  the creation time in Hungary local time (`Europe/Budapest`, including
  seconds). Place names are filled from reverse geocoding when available and
  can be edited for every event from the shift history; the field label and icon
  follow the event type (`Étterem neve` / `Átadás helye`). The event editor can
  also change an event's timestamp and position, or delete it when the order
  sequence stays valid. On closed shifts (including manually added missed
  shifts) new pickup or drop-off events can be added after the fact with the
  `+` button above the order list: type, timestamp inside the shift interval,
  map-tapped position and place name. Retroactive events never modify the
  recorded route, route file or distance.
- **Undo last event** — while a shift is active, the map can undo the most
  recent pick-up or drop-off if the order invariant stays valid.
- **Only drop-offs count** — pickups are visible on the map and in the shift
  detail, but the drop counter and statistics count drop-offs only (recorded
  drop-off events plus the manual drop count of a manually added missed shift).
  For recorded order events `pickups >= drop-offs >= 0` is enforced in the
  shared engine, the map and the Live Activity alike; pickups never increase
  the drop count or earnings.
- **History** — shifts grouped by month, `Mind` / `Aktív` / `Lezárt` filters,
  and a **Kimaradt műszak** action to add a missed closed shift by hand
  (start/end, payout, distance and drop count; no route or pins). The detail
  screen has an interactive route map, metrics, order list, payout field, event
  editing/deletion, retroactive event addition on closed shifts and shift
  start/end editing; whole shifts can also be deleted. Every shift has a payout
  field: enter the amount you actually earned
  for that shift (or leave it empty), and the monthly history header and the
  Statistics periods follow.
- **Statistics** — `Hét` / `Hónap` / `Összes` periods with distance, drops,
  earnings, earnings per hour, average per drop, a 7-day drop chart and the
  best days. Earnings are the sum of the amounts entered per shift.
- **Optional cloud account** — email / Google sign-in (the Sign in with Apple
  button is present but currently disabled and explains that it is
  unavailable), a skippable first-launch auth gate, a status bubble (green when
  signed in, amber in local mode), and a “Felhasználó 💼” section in Settings.
  The app stays fully usable without an account.
- **Optional cloud sync** — closed shifts (including events, route, payout and
  manual drop count) are uploaded after sign-in; a new device can restore them.
  Last-write-wins, soft delete, and a local-first UI.
- **Settings** — haptics, location permission status, background-tracking info,
  account/sync controls, data reset, diagnostics (shown while Developer Mode is
  active), a **Térkép információ** card in Névjegy (Apple Maps + OpenStreetMap
  attribution with a link to openstreetmap.org) and the tester-account-gated
  **Developer Mode**.
- **Live Activity** — Lock Screen card and Dynamic Island with pickup/drop-off
  buttons while a shift runs. The collapsed Dynamic Island keeps the distance
  and the pickup / drop-off counters next to the clock, and switches to compact
  icon-only content in a width-limited landscape island. The same activity
  renders in StandBy and in the small family on Apple Watch Smart Stack and the
  CarPlay dashboard. Its UI lives in the embedded `DeliveryStatLiveActivity`
  extension.
- **Shared state** — shift metadata is stored in the App Group container as JSON
  (`deliveryStat-state.json`), with each shift's route in its own
  `deliveryStat-routes/<shift-id>.json`. A `UserDefaults` mirror is used as a
  fallback when the shared container is unavailable. The Live Activity receives
  its content through `Activity.update(...)`.
- **Design** — dark grey / green / amber palette, amber pickups, lime drop-offs,
  native Liquid Glass surfaces (`glassEffect`) everywhere: tab bar, map HUD,
  pins, buttons, callouts, chips and cards. System controls (sheets, toolbars,
  dialogs, text fields) adopt the iOS 27 Liquid Glass look automatically.

## Requirements

| Item | Value |
|---|---|
| Xcode | 27 or newer (iOS 27 SDK; required by the iOS 27 deployment target) |
| iOS deployment target | iOS 27.0 |
| Device | iPhone (background location and Live Activity are best tested on a real device) |
| Apple ID | Free account works for personal installs; paid account for TestFlight |
| App Group | `group.com.negahadan.deliverystat` |

## Identifiers

| Thing | Identifier |
|---|---|
| App bundle ID | `com.negahadan.deliverystat` |
| Extension bundle ID | `com.negahadan.deliverystat.liveactivity` |
| App Group | `group.com.negahadan.deliverystat` |

If another team already owns the bundle IDs, change them in Xcode (or in
`DeliveryStat.xcodeproj/project.pbxproj`) and update the App Group string in:

- `DeliveryStat/DeliveryStat.entitlements`
- `DeliveryStatLiveActivity/DeliveryStatLiveActivity.entitlements`
- `DeliveryStat/Shared/SharedModels.swift` (`SharedConfig.appGroupID`)

## Open and run

Xcode requires macOS. From this Windows PC, see
[`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md) for the build/sign/install
options.

Before the first run, complete the backend setup in
[`docs/BACKEND_SETUP.md`](docs/BACKEND_SETUP.md): Supabase / Google Cloud /
Apple / hCaptcha configuration and `Config/Secrets.xcconfig`. The Sign in with
Apple button stays disabled in the app until its capability and Supabase Apple
provider are configured.

1. Open `DeliveryStat.xcodeproj` in Xcode 27 or newer.
2. Select the **DeliveryStat** target → **Signing & Capabilities**:
   - choose your **Team**,
   - add the **App Groups** capability and enable
     `group.com.negahadan.deliverystat`.
3. Select the **DeliveryStatLiveActivity** extension target and do the same (same
   Team, same App Group). The extension hosts the Live Activity UI and is
   embedded in the app automatically.
4. Select an iPhone and press **Run**.

The simulator can show the UI and the map, but real background route recording
and the Live Activity are meant for a physical iPhone.

## First run and permissions

- The map requests location access the first time you start a shift.
- Grant **When In Use** first; the app then asks for **Always** so the route keeps
  recording in the background while the shift is active.
- If location is denied, the map still opens, but the route and distance cannot
  be recorded. The settings screen links to the system settings.
- `UIBackgroundModes` contains `location` in `DeliveryStat/Info.plist`. The app
  checks for it before enabling background updates, so a misconfigured
  `Info.plist` cannot crash the app.

## Live Activity

While a shift runs, a Live Activity appears on the Lock Screen and in the
Dynamic Island. Its buttons record pickups and drop-offs without opening the
app. Stopping a shift is intentionally not on the card (a single tap could end
it by accident); use the slide-to-confirm **Műszak befejezése** control in the
main app instead. The card is rendered by the embedded `DeliveryStatLiveActivity`
extension; the app pushes the current shift state to it.

## Developer Mode

Developer Mode is available only to a signed-in **tester account**: the account
must have `app_metadata.dev_mode == true` in Supabase (see the *Tester fiók /
DevMode* section of [`docs/BACKEND_SETUP.md`](docs/BACKEND_SETUP.md)). Guests,
regular accounts and builds without a Supabase configuration never see the
Developer Mode control. There is no in-app password; the tester account
credentials are the gate.

On a fresh install Developer Mode starts off and is enabled from Settings when
an eligible tester is signed in. The enabled state is remembered per user and
restored on the next launch or sign-in only for the same tester account;
signing out or revoking the metadata flag turns it off. It also works in
Release builds.

It replaces the real GPS stream with a simulated position for testing route
recording, pickups and drop-offs without moving. It includes arrow-pad movement
(5 / 20 / 100 m steps), tap-to-**Teleport** with a confirmation prompt, and a
simulated position marker. Recorded route gaps over 50 m and teleport jumps are
road-routed via MapKit directions and drawn as amber dashed segments; normal
recorded runs and simulated arrow steps are drawn as the solid green route.
Simulated steps (from 0.5 m) count toward distance, while a teleport jump is
deliberately **excluded from the distance statistics**.

## Project layout

```
DeliveryStat/
├── DeliveryStat.xcodeproj
├── DeliveryStat/
│   ├── DeliveryStatApp.swift       # App entry, environment injection
│   ├── RootView.swift              # Four Hungarian tabs + sync bubble
│   ├── Theme.swift                 # Palette, cached formatters, glass surfaces
│   ├── Components.swift            # Headers, badges, metric tiles, rows
│   ├── PrivacyInfo.xcprivacy       # Required-reason manifest (UserDefaults)
│   ├── Services/
│   │   ├── AppState.swift          # Core Location, permissions, persistence
│   │   ├── SupabaseConfig.swift    # Info.plist -> Supabase client + validation
│   │   ├── AccountStore.swift      # Session + auth operations
│   │   ├── SyncCoordinator.swift   # Local <-> Supabase sync, account quarantine
│   │   ├── SyncJournal.swift       # Dirty/deleted/pull bookkeeping, migration
│   │   ├── RemoteShift.swift       # PostgREST row mapping
│   │   ├── GoogleSignInCoordinator.swift
│   │   ├── CaptchaService.swift
│   │   ├── RouteSnapper.swift
│   │   ├── AddressResolver.swift
│   │   └── StreetDetailService.swift
│   ├── Shared/
│   │   ├── SharedModels.swift      # Codable state, shifts, events, settings
│   │   ├── SharedStore.swift       # Metadata + route files, fallbacks
│   │   ├── ShiftEngine.swift       # Shared state transitions
│   │   ├── ShiftActivity.swift     # Live Activity attributes + actions
│   │   └── BudapestDistricts.swift # Bundled OSM district geometries + label metadata
│   ├── Views/
│   │   ├── MapView.swift           # Live map, controls, clickable pins, DevMode
│   │   ├── HistoryView.swift       # Month groups, filters, detail, editors
│   │   ├── StatisticsView.swift    # Period metrics, chart, best days
│   │   ├── SettingsView.swift      # Haptics, permissions, account, data, DevMode, map info
│   │   ├── Auth/
│   │   │   ├── LaunchGateView.swift
│   │   │   ├── AuthView.swift
│   │   │   ├── OfflineWarningSheet.swift
│   │   │   ├── ForgotPasswordSheet.swift
│   │   │   └── AppleSignInButton.swift
│   │   └── Components/
│   │       └── SyncStatusBubble.swift
│   ├── Assets.xcassets
│   └── DeliveryStat.entitlements
├── DeliveryStatLiveActivity/
│   ├── ShiftLiveActivity.swift     # Live Activity UI (Lock Screen + Dynamic Island)
│   ├── PrivacyInfo.xcprivacy       # Required-reason manifest (UserDefaults)
│   ├── Info.plist
│   └── DeliveryStatLiveActivity.entitlements
├── DeliveryStatTests/              # Unit tests, run by the CI job
│   ├── AuthValidatorTests.swift    # + ConfigValidationTests, DevModePolicyTests
│   ├── PayoutTests.swift
│   ├── ShiftEngineTests.swift
│   ├── SharedStoreTests.swift
│   ├── StreetDetailTests.swift      # District labels + street-detail merge
│   └── SyncJournalTests.swift
├── Config/
│   ├── Base.xcconfig
│   └── Secrets.example.xcconfig
├── supabase/
│   ├── migrations/
│   │   ├── 20261212000000_create_shifts.sql
│   │   ├── 20261220000000_add_manual_drop_count.sql
│   │   └── 20261220000100_harden_shifts_privileges.sql
│   └── functions/delete-account/index.ts
├── docs/
│   ├── adr/                        # Architecture decisions (ADR-0001: iOS 27 / Xcode 27 / Liquid Glass)
│   ├── agents/                     # Agent skills config (issue tracker, triage labels, domain docs)
│   ├── BACKEND_SETUP.md            # Supabase / Google / Apple / hCaptcha setup
│   ├── IOS_BUILD_SHIP.md
│   └── SUPABASE_SYNC_DEPLOY.md
├── .out-of-scope/                  # Rejected feature decisions (map-provider-switch.md)
├── .github/workflows/ios-ci.yml    # build + test, unsigned .ipa for sideload
└── scripts/                        # CI retry, archive, icon, GitHub helpers
```

Active bugs, ideas, and specs are tracked as
[GitHub issues](https://github.com/viktoreory/delivery-stat-ios-build/issues).
Rejected enhancements are recorded in `.out-of-scope/` (for example
`map-provider-switch.md`: Apple Maps stays the only base map provider, OSM is
used only as a supplemental data source).

## Data and statistics

- Shift metadata is stored as JSON in the App Group container:
  `deliveryStat-state.json` (with a `.bak` rollback copy). Each shift's route
  points live in `deliveryStat-routes/<shift-id>.json`. A `UserDefaults` mirror
  is used when the shared container is unavailable (for example in some
  simulator setups); routes fall back to the app-local Application Support
  directory. Live Activity actions read and update only the small metadata
  store.
- There is **no pre-set fee**: each shift has an optional `payout` value. Open
  the shift in **Előzmények** and type the amount you actually earned; empty
  means the shift is excluded from earnings. The monthly history header and the
  Statistics periods are built from the entered amounts.
- Statistics count **drop-offs**: recorded drop-off events plus the manual drop
  count of a manually added missed shift. Pickups never increase the drop count
  or earnings.
- Saved pins are clickable: the callout shows the coordinate and the exact
  creation timestamp in Hungary local time (`Europe/Budapest`, with seconds).
- GPS fixes are smoothed and distance is measured with an odometer anchor:
  only segments of at least 15 m travelled at driving speed (at least 2 m/s)
  count, while walking, slow movement and GPS drift do not inflate the
  distance. Impossible jumps (> 45 m/s) are rejected, route points keep a ~4 m
  resolution, and a slow or stationary anchor is rebased after 10 s.
- Order invariant for recorded events: `felvett rendelés >= leadott rendelés >= 0`.
  A drop-off without an undelivered pickup is rejected with a clear message in
  the app and disabled controls in the Live Activity. The same invariant applies
  to events added retroactively to a closed shift, and such events leave the
  recorded route and distance untouched. The manual drop count of a missed
  shift is stored separately and is not part of the pickup/drop-off sequence.
- Without an account nothing is uploaded; all data stays on the device. When you
  sign in, closed shifts (including events, route, payout and manual drop count)
  are synced to your Supabase project (see
  [`docs/SUPABASE_SYNC_DEPLOY.md`](docs/SUPABASE_SYNC_DEPLOY.md)). The active
  shift is never uploaded or overwritten by remote data.

## Build and ship from Windows

- **Compile check + sideload IPA:** `.github/workflows/ios-ci.yml` builds the app
  and runs the tests on a macOS runner on every push; every pushed branch also
  produces an unsigned `DeliveryStat-unsigned.ipa` artifact (`unsigned-ipa`) that
  can be sideloaded to a phone before merging to `main`.
- **Runner:** CI runs on the `xcode-27` GitHub-hosted image (macOS 27, arm64,
  Xcode 27), the only image with the iOS 27 SDK. Every push/dispatch also runs a
  `retry` job on `ubuntu-latest`: if the macOS jobs are still queued after 3
  minutes, or were all cancelled without a runner, it re-dispatches the same
  branch on `xcode-27` (the new run shares the concurrency group and cancels
  the old one). A real job failure is not retried.
  `scripts/ci-auto-retry.ps1` remains a local fallback.
- **Signed `.ipa`:** `scripts/archive-ios.sh` runs on macOS or in CI.
- **No Mac at all?** Use TestFlight with a paid Apple Developer account — details
  and cost comparison in [`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md).

## Customize

- Change the palette in `DeliveryStat/Theme.swift`.
- Change bundle IDs / App Group as described above.
- Replace the app icon in `Assets.xcassets/AppIcon.appiconset` (keep it 24-bit
  RGB without an alpha channel for App Store submission). The current 1024×1024
  icon is full-bleed artwork (no pre-rounded corners); the in-app
  `AppLogo.imageset` (`app-logo.png` 128×128, `@2x` 256×256, `@3x` 384×384) is
  a downscaled copy of it. `scripts/make-icon.ps1` can generate a simple
  procedural alternative.
