# DeliveryStat

Native SwiftUI iPhone app for tracking delivery shifts on a live map. The entire
interface is Hungarian, distances are shown in **km**, and money in **Ft**.

The app opens directly on the GPS map. Start a shift, drive, and mark pickups and
drop-offs with the two glass pin buttons. Everything is recorded locally, and
interactive Home Screen widgets let you start/stop a shift or mark an order
without opening the app.

## What works

- **Live map first** — real, interactive MapKit map with the current position,
  recorded route polyline, start flag, district borders, and clickable order
  pins. Zoom in/out, recenter, and lock the map to north.
- **Shift tracking** — start/stop a shift, live **HH:MM:SS** timer, distance,
  drop count and earnings. GPS keeps recording in the background while a shift
  is active.
- **Pickup / drop-off pins** — amber for `Rendelés felvétele`, lime for
  `Rendelés leadása`. Each pin stores its coordinate, timestamp and an optional
  restaurant name. Tapping a pin shows the resolved road/house number, the
  exact location and the creation time in Hungary local time
  (`Europe/Budapest`, including seconds). Restaurant names are filled from
  reverse geocoding when available and can be edited for every event from the
  shift history.
- **Only drop-offs count** — pickups are visible on the map and in the shift
  detail, but the counter and earnings only use drop-offs. Every drop-off needs
  a previously recorded pickup: `pickups >= drop-offs >= 0` is enforced in the
  shared engine, the map, the widget and the Live Activity alike.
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
- **Home Screen widgets** — small and medium WidgetKit widgets with interactive
  buttons for start/stop, pickup and drop-off.
- **Live Activity** — Lock Screen card and Dynamic Island with pickup/drop-off
  buttons while a shift runs. Its UI lives in the embedded widget extension, so
  the `-nowidget` sideload variant skips it instead of showing an empty black
  card.
- **Shared state** — the app and widget extension read/write the same App Group
  container, with a `UserDefaults` mirror as a fallback.
- **Design** — dark grey / green / amber palette, amber pickups, lime drop-offs,
  custom Liquid-Glass-style surfaces built with public iOS 17 APIs. Every pin,
  map control and action button uses the same translucent, tinted glass
  treatment.

## Requirements

| Item | Value |
|---|---|
| Xcode | 16.3 or newer (required by `supabase-swift` 2.55.8 / Swift 6.1) |
| iOS deployment target | iOS 17.0 |
| Device | iPhone (background location and widgets are best tested on a real device) |
| Apple ID | Free account works for personal installs; paid account for TestFlight |
| App Group | `group.com.negahadan.deliverystat` |

## Identifiers

| Thing | Identifier |
|---|---|
| App bundle ID | `com.negahadan.deliverystat` |
| Widget bundle ID | `com.negahadan.deliverystat.widget` |
| App Group | `group.com.negahadan.deliverystat` |
| Widget kind | `DeliveryStatWidget` |

If another team already owns the bundle IDs, change them in Xcode (or in
`DeliveryStat.xcodeproj/project.pbxproj`) and update the App Group string in:

- `DeliveryStat/DeliveryStat.entitlements`
- `DeliveryStatWidget/DeliveryStatWidget.entitlements`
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
3. Select the **DeliveryStatWidget** target and do the same (same Team, same
   App Group). The widget target is embedded in the app automatically.
4. Select an iPhone and press **Run**.

The simulator can show the UI and the map, but real background route recording
and interactive widgets are meant for a physical iPhone.

## First run and permissions

- The map requests location access the first time you start a shift.
- Grant **When In Use** first; the app then asks for **Always** so the route keeps
  recording in the background while the shift is active.
- If location is denied, the map still opens, but the route and distance cannot
  be recorded. The settings screen links to the system settings.
- `UIBackgroundModes = location` is already configured in the project. The app
  checks for it before enabling background updates, so a misconfigured
  `Info.plist` cannot crash the app.

## Widgets

1. Long-press the Home Screen → **+** → search **DeliveryStat**.
2. Choose the small or medium widget.
3. The buttons start/stop a shift and mark pickups/drop-offs.

Widget actions use the **last location saved by the app**, because a widget
extension cannot reliably request a fresh GPS fix. Open the app once before using
the widget so a location is available. If no coordinate exists yet, pickup and
drop-off buttons do nothing; start/stop still works. The drop-off button stays
disabled until there is an open pickup to deliver.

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
drop-offs, tap pins for the resolved road + house number, coordinates, restaurant
name and Budapest timestamps, edit restaurant names from the history, set a
per-shift payout in history, browse statistics, and switch between the four tabs.
Sample shifts are generated relative to today's date.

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
├── DeliveryStatWidget/
│   ├── DeliveryStatWidget.swift    # Small/medium widget layouts
│   ├── WidgetIntents.swift         # Interactive App Intents
│   ├── PrivacyInfo.xcprivacy       # Required-reason manifest (UserDefaults)
│   ├── Info.plist
│   └── DeliveryStatWidget.entitlements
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
│   ├── migrations/20261212000000_create_shifts.sql
│   └── functions/delete-account/index.ts
├── preview/
│   ├── index.html                  # Interactive browser mock
│   └── districts.js                # Simplified OSM district boundaries
├── docs/
│   ├── BACKEND_SETUP.md            # Supabase / Google / Apple / hCaptcha setup
│   ├── BUGFIX_PLAN.md              # 2026-12-15 fix plan & log (#1–#41)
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
  disabled controls in the widget/Live Activity.
- Without an account nothing is uploaded; all data stays on the device. When you
  sign in, closed shifts are synced to your Supabase project (see
  [`docs/SUPABASE_SYNC_DEPLOY.md`](docs/SUPABASE_SYNC_DEPLOY.md)). The active
  shift is never uploaded or overwritten by remote data.

## Build and ship from Windows

- **Compile check:** `.github/workflows/ios-ci.yml` builds the app on a macOS
  runner on every push (unsigned, no secrets needed).
- **Signed `.ipa`:** `scripts/archive-ios.sh` runs on macOS or in CI.
- **No Mac at all?** Use TestFlight with a paid Apple Developer account — details
  and cost comparison in [`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md).

## Customize

- Change the palette in `DeliveryStat/Theme.swift`.
- Change bundle IDs / App Group as described above.
- Replace the app icon in `Assets.xcassets/AppIcon.appiconset` (keep it 24-bit
  RGB without an alpha channel for App Store submission). The current 1024×1024
  icon is full-bleed artwork (no pre-rounded corners); the preview favicon/logo
  (`preview/app-icon.png`, 256×256) is a downscaled copy of it.
  `scripts/make-icon.ps1` can generate a simple procedural alternative.
