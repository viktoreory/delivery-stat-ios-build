# DeliveryStat

A native SwiftUI iPhone app template for tracking delivery statistics.

The app uses a dark-grey, green, and amber visual system inspired by the supplied reference. It includes four pages and a custom bottom navigation bar:

- **Home** — route preview, delivery offers, and today's summary
- **History** — search placeholder, filters, and grouped delivery history
- **Statistics** — weekly metrics, bar chart, performance, and top days
- **Settings** — profile and grouped preference placeholders

Only switching between the four pages is functional. Every other control is a static placeholder for future implementation.

## Open and run

Xcode requires macOS. From this Windows PC, the build/sign/install path is:
see [`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md).

1. Open `DeliveryStat.xcodeproj` in Xcode 15 or newer (on a Mac).
2. Select the **DeliveryStat** scheme and an iPhone simulator.
3. Press **Run**.

To run on a physical device, choose your development team under **Signing & Capabilities**.
The bundle identifier is now `com.negahadan.deliverystat` — change it to something unique
if another team already owns that name.

### Build from Windows

- **Compile check on every push:** `.github/workflows/ios-ci.yml` builds the app on a
  macOS runner (unsigned, no secrets needed).
- **Signed `.ipa`:** `scripts/archive-ios.sh` (runs on macOS or in CI).
- **No Mac at all?** Use TestFlight with a paid Apple Developer account — details and
  cost comparison in [`docs/IOS_BUILD_SHIP.md`](docs/IOS_BUILD_SHIP.md).

## Preview without Xcode

Open `preview/index.html` in any browser for a pixel-style preview of the four screens inside an iPhone frame. The bottom tabs work; the rest of the UI is static, matching the SwiftUI template. This preview is a design reference only — the Xcode project is the actual app.

## Project structure

```
DeliveryStat/
├── DeliveryStat.xcodeproj
├── preview/
│   └── index.html              # Browser preview of the four screens
└── DeliveryStat/
    ├── DeliveryStatApp.swift
    ├── RootView.swift          # Tab state and custom bottom bar
    ├── Theme.swift             # Color palette and surface styling
    ├── Components.swift        # Shared headers, badges, rows, metrics
    ├── Views/
    │   ├── HomeView.swift
    │   ├── HistoryView.swift
    │   ├── StatisticsView.swift
    │   └── SettingsView.swift
    ├── Assets.xcassets         # Accent color and generated app icon
    └── Preview Content/
```

## Customize

- Change the palette in `DeliveryStat/Theme.swift`.
- Replace each page's placeholder content in `DeliveryStat/Views/`.
- Add real navigation by replacing the placeholder rows with `NavigationLink` destinations.
- Replace the static values in `HistoryView.swift` and `StatisticsView.swift` with your data model when you are ready.

## Notes

- The app is intentionally locked to a dark appearance.
- All statistics and history entries are sample placeholder values.
- The route preview is a SwiftUI drawing, not a live map.
- The project targets iOS 17 and uses only SwiftUI.
