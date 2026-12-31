# Map Provider Switching

This project keeps Apple Maps (MapKit) as its only base map provider. The map
style is not user-selectable in Settings, and no Google Maps SDK or OSM raster
tile layer will be added.

## Why this is out of scope

DeliveryStat is iOS-first, and there is no multi-platform or cross-platform
port planned. On iOS, Apple Maps is the native, free, stable choice and is
already integrated through SwiftUI `Map` / MapKit.

Switching the base map provider is not a small settings change:

- SwiftUI `Map` does not support custom raster tiles, so showing OSM tiles
  would require replacing the map surfaces with an `MKMapView` +
  `MKTileOverlay` implementation.
- Every overlay and interaction built on the current map — district polygons,
  house numbers and one-way arrows from Overpass, the active-shift route and
  jump segments, start/order pins, callouts, north lock, dev-mode teleport,
  and the history/route map and position picker — would have to be
  reimplemented and kept at feature parity for the second provider.
- Google Maps would additionally require an API key, billing, a separate SDK
  and its own attribution, and would replace the native SwiftUI map content
  entirely.

The gaps in Apple's native map that motivated the request are addressed by
supplemental overlays drawn on top of Apple Maps, not by replacing the base
map. OpenStreetMap therefore remains only a supplemental data source for:

1. The street-level overlay (house numbers and one-way arrows via Overpass,
   handled by `StreetDetailService`).
2. District boundaries and district labels (derived from OSM data, tracked
   in #30).

## Prior requests

- #29: "Térkép-szolgáltató váltása" — choose between Apple Maps / Google Maps /
  OSM-based tiles in Settings.
