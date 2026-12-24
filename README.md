# DeliveryStat

Native SwiftUI iPhone app for tracking delivery shifts on a live map. The entire
interface is Hungarian, distances are shown in **km**, and money in **Ft**.

The app opens directly on the GPS map. Start a shift, drive, and mark pickups and
drop-offs with the two glass pin buttons. Everything is recorded locally, and a
Live Activity lets you see the running shift and mark orders from the Lock Screen
and Dynamic Island.

## What works

- **Live map first** — real, interactive MapKit map with the current position,
  recorded route polyline, start flag, district borders, and clickable order
  pins. Zoom in/out, recenter, and lock the map to north.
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
  follow the event type (`Étterem neve` / `Átadás helye`).
- **Only drop-offs count** — pickups are visible on the map and in the shift
  detail, but the counter and earnings only use drop-offs. Every drop-off needs
  a previously recorded pickup: `pickups >= drop-offs >= 0` is enforced in the
  shared engine, the map and the Live Activity alike.
- **History** — shifts grouped by month, `Mind` / `Aktív` / `Lezárt` filters,
  detail screen with an interactive route map, metrics, order list and delete.
  Every shift has an empty **payout** cell: enter the amount you actually earned
  for that shift (or leave it empty), and the daily/monthly sums follow.
- **Statistics** — `Hét` / `Hónap` / `Összes` periods with distance, drops,
  earnings, earnings per hour, a 7-day drop chart and the best days. Earnings are
  the sum of the amounts entered per shift.
- **Optional cloud account** — email / Apple / Google sign-in, first-launch auth
  gate, a faint green/red sync status bubble, and a “Felhasználó 💼” section in
  Settings. The app stays fully usable without an account.
- **Optional cloud sync** — closed shifts (including events and route) are
  uploaded after sign-in; a new device can restore them. Last-write-wins,
  soft delete, and a local-first UI.
- **Settings** — haptics, location permission status, background-tracking info,
  account/sync controls, data reset, diagnostics and the password-protected
  **Developer Mode**.
- **Live Activity** — Lock Screen card and Dynamic Island with pickup/drop-off
  buttons while a shift runs. Its UI lives in the embedded `DeliveryStatLiveActivity`
  extension.
- **Shared state** — the app stores state in the App Group container, with a
  `UserDefaults` mirror as a fallback. The Live Activity receives its content
  through `Activity.update(...)`.
- **Design** — dark grey / green / amber palette, amber pickups, lime drop-offs,
  custom Liquid-Glass-style surfaces built with public iOS 17 APIs. Every pin,
  map control and action button uses the same translucent, tinted glass
  treatment.

## Requirements

| Item | Value |
|---|---|
| Xcode | 16.3 or newer (required by `supabase-swift` 2.55.8 / Swift 6.1) |
| iOS deployment target | iOS 17.0 |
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
Apple / hCaptcha configuration and `Config/Secrets.xcconfig`.

1. Open `DeliveryStat.xcodeproj` in Xcode 16.3 or newer.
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
- `UIBackgroundModes = location` is already configured in the project. The app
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

Settings → **Developer Mode** (also available in Release builds, protected by
the developer password) turns on simulated GPS for testing route recording,
pickups and drop-offs without moving. It includes arrow-pad movement (5 / 20 /
100 m steps), tap-to-**Teleport** with a confirmation prompt, a simulated
position marker, and route snapping via MapKit directions. Normal simulated
steps count toward distance, while a teleport jump is deliberately **excluded
from the distance statistics** and drawn as an amber dashed line instead of the
solid green traveled route. This mirrors the browser preview's test mode.

## Preview without Xcode

Open `preview/index.html` in any browser. It is an **interactive Hungarian mock**
of the real app: start/stop a shift, follow your real browser GPS position while
recording, pan/zoom a live Budapest map with district borders, add pickups and
drop-offs, tap pins for the resolved road + house number, coordinates, place
name and Budapest timestamps, edit place names (restaurant / handover place) from
the history, set a per-shift payout in history, browse statistics, and switch
between the four tabs. Sample shifts are generated relative to today's date.

The preview uses MapLibre GL with a dark raster basemap (Esri/OpenStreetMap) and
simplified OpenStreetMap district boundaries bundled in `preview/districts.js`.
An internet connection is needed for map tiles. It asks the browser for GPS
permission; if location is unavailable or denied it stays at a clearly marked
static Budapest fallback instead of simulating movement. Pin addresses are
reverse-geocoded with OpenStreetMap Nominatim. The real iOS app uses Apple MapKit,
bundled district geometries and `CLGeocoder` instead. The preview is a
design/reference tool only — the Xcode project is the actual app. It does not read
the app's data.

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
│   │   ├── SharedStore.swift       # App Group JSON + UserDefaults mirror
│   │   ├── ShiftEngine.swift       # Shared state transitions
│   │   ├── ShiftActivity.swift     # Live Activity attributes + actions
│   │   └── BudapestDistricts.swift # Bundled OSM district geometries
│   ├── Views/
│   │   ├── MapView.swift           # Live map, controls, clickable pins
│   │   ├── HistoryView.swift       # Month groups, filters, shift detail
│   │   ├── StatisticsView.swift    # Period metrics, chart, best days
│   │   ├── SettingsView.swift      # Haptics, permissions, account, data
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
│   ├── AuthValidatorTests.swift    # + ConfigValidationTests
│   ├── PayoutTests.swift
│   ├── ShiftEngineTests.swift
│   ├── SharedStoreTests.swift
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
├── preview/
│   ├── index.html                  # Interactive browser mock
│   └── districts.js                # Simplified OSM district boundaries
├── docs/
│   ├── BACKEND_SETUP.md            # Supabase / Google / Apple / hCaptcha setup
│   ├── BUGFIX_PLAN.md              # 2026-12-15 fix plan (#1–#41) + later updates
│   ├── BUGS.md                     # Audit findings and their status
│   ├── IDEAS.md                    # Idea backlog
│   ├── IOS_BUILD_SHIP.md
│   └── SUPABASE_SYNC_DEPLOY.md
├── .github/workflows/ios-ci.yml    # build + test, unsigned .ipa for sideload
└── scripts/                        # Archive, icon, GitHub helpers
```

## Data and statistics

- State is stored as JSON in the App Group container:
  `deliveryStat-state.json`. A `UserDefaults` mirror is used when the shared
  container is unavailable (for example in some simulator setups).
- There is **no pre-set fee**: each shift has an optional `payout` value. Open
  the shift in **Előzmények** and type the amount you actually earned; empty
  means the shift is excluded from earnings. The monthly summary and statistics
  are built from the entered amounts.
- Statistics only count **drop-off** events. Pickups never increase the drop
  count or earnings.
- Saved pins are clickable: the callout shows the coordinate and the exact
  creation timestamp in Hungary local time (`Europe/Budapest`, with seconds).
- Route points are filtered: tiny movements (< 4 m) and impossible jumps
  (> 45 m/s) are ignored.
- Order invariant: `felvett rendelés >= leadott rendelés >= 0`. A drop-off
  without an undelivered pickup is rejected with a clear message in the app and
  disabled controls in the Live Activity.
- Without an account nothing is uploaded; all data stays on the device. When you
  sign in, closed shifts are synced to your Supabase project (see
  [`docs/SUPABASE_SYNC_DEPLOY.md`](docs/SUPABASE_SYNC_DEPLOY.md)). The active
  shift is never uploaded or overwritten by remote data.

## Build and ship from Windows

- **Compile check + sideload IPA:** `.github/workflows/ios-ci.yml` builds the app
  and runs the tests on a macOS runner on every push; every pushed branch also
  produces an unsigned `DeliveryStat-unsigned.ipa` artifact (`unsigned-ipa`) that
  can be sideloaded to a phone before merging to `main`.
- **Runner rotation:** `runs-on` follows the `CI_RUNNER` repository variable
  (`gh variable set CI_RUNNER --body macos-15`, default `macos-15`). Every
  push/dispatch also runs a `rotate` job on `ubuntu-latest`: if the macOS jobs
  are still queued after 5 minutes it dispatches the same branch on the next
  pool, so no workflow edit, extra commit, cron schedule or local watcher is
  needed. `scripts/ci-auto-retry.ps1` remains a local fallback.
- **Signed `.ipa`:** `scripts/archive-ios.sh` runs on macOS or in CI.
- **No Mac at all?** Use TestFlight with a paid Apple Developer account — details
  and cost comparison in [`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md).

## Customize

- Change the palette in `DeliveryStat/Theme.swift`.
- Change bundle IDs / App Group as described above.
- Replace the app icon in `Assets.xcassets/AppIcon.appiconset` (keep it 24-bit
  RGB without an alpha channel for App Store submission). The current 1024×1024
  icon is full-bleed artwork (no pre-rounded corners); the preview favicon/logo
  (`preview/app-icon.png`, 256×256) and the in-app `AppLogo.imageset`
  (`app-logo.png` 128×128, `@2x` 256×256, `@3x` 384×384) are downscaled copies
  of it. `scripts/make-icon.ps1` can generate a simple procedural alternative.
