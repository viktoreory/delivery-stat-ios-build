# Target iOS 27 with Xcode 27 and native Liquid Glass

DeliveryStat now has a minimum deployment target of iOS 27.0 and builds with the iOS 27 SDK (Xcode 27 on the `xcode-27` GitHub runner). The original iOS 17.0 target was set in the first commit without a recorded rationale and only existed because the code used the SwiftUI MapKit generation introduced in iOS 17 and the CI toolchain was Xcode 16. The app is a single-developer personal project tested on an iOS 27 iPhone, and the next App Store SDK requirement (April 2027) already demands the iOS 27 SDK, so targeting 26 or keeping availability gates would only add untested fallback paths. All glass surfaces move from the hand-built iOS 17 imitation to native Liquid Glass (`glassEffect`), including content cards; readability is verified on a real device and fixed afterwards. The Live Activity adopts the iOS 27 presentation contexts (landscape Dynamic Island with limited width, StandBy, and the small family for Apple Watch and CarPlay). iPhone Duo is explicitly out of scope.

## Considered Options

- Keep iOS 17 and gate iOS 26/27 APIs with `#available`: preserves older devices, but adds fallback paths that the single maintainer cannot test.
- Target iOS 26 with the Xcode 26 SDK (`macos-26` runners): avoids one SDK bump, but the App Store requires the iOS 27 SDK from April 2027 and the developer's phone already runs iOS 27.
- Keep the custom glass surfaces next to the native ones: rejected, because system controls adopt Liquid Glass automatically when built with the iOS 27 SDK, so a second visual language would remain anyway.
- Adopt iPhone Duo or other optional iOS 27 APIs (item-based alerts, toolbar overflow, reorderable containers): skipped; there is no Duo audience and no current feature needs them.

## Consequences

- `xcode-27` is the only GitHub-hosted image with Xcode 27 and it is arm64-only. There is no Intel fallback pool; when the macOS jobs stay queued for 3 minutes, CI retries the same pool instead of rotating.
- iOS 26 devices cannot install the app. Lowering the target later requires adding `#available` gates for every iOS 27 API in use, including the Live Activity adaptations.
- Custom glass surfaces must remain legible across both extremes of the iOS 27 Liquid Glass transparency setting.
