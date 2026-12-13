# TreeNet-Tracker

Research on elevated TreeNets within 30 miles of San Jose, CA, plus an iPhone app to browse it.

- **Report:** [research/REPORT.md](research/REPORT.md)
- **Data:** [data/treenets.json](data/treenets.json) (full discovery database), [GeoJSON](data/treenets.geojson), [KML](data/treenets.kml)
- **Web map:** `web/map.html` (open in a browser; Leaflet + OpenStreetMap)
- **iOS app:** `ios/` (SwiftUI, iOS 17+). Built by GitHub Actions into an unsigned `.ipa`, attached to each [release](../../releases).

## Install on iPhone with Sideloadly
1. Download `TreeNetTracker.ipa` from the latest release.
2. Open Sideloadly, plug in the iPhone, drag in the IPA, enter your Apple ID, Start.
3. On the phone: Settings → General → VPN & Device Management → trust your Apple ID. On iOS 16+, also enable Developer Mode (Settings → Privacy & Security).
4. Free Apple IDs expire the signature after 7 days; re-sideload to refresh.

## Open the map data in Google Earth / My Maps
- Google Earth: File → Import → `treenets.kml`.
- Google My Maps: Create map → Import → `treenets.kml`.

All TreeNet markers are approximate, triangulated search areas with a stated radius and reasoning. No exact net coordinates could be established.
