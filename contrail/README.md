# Contrail

A live flight tracker for iPhone and the web. It merges every free aircraft network into one map,
with dark, street, light, satellite and FAA aviation-chart base maps.

| Part | Where | What it is |
| --- | --- | --- |
| Web app | `contrail/` (this folder) | One static page, served by GitHub Pages at `https://ugenethehobo.github.io/contrail/` |
| Relay | `contrail/relay/` | Small Vercel service that merges the sources for the web app |
| iOS app | `contrail/ios/` | SwiftUI + MapLibre Xcode project, iOS 17+ |

## Live sources (all free)

| Source | Web (direct) | Web (relay) | iOS |
| --- | --- | --- | --- |
| adsb.lol | ✓ | ✓ | ✓ |
| adsb.fi | if the site allows it | ✓ | ✓ |
| airplanes.live | if the site allows it | ✓ | ✓ |
| ADSB One | if the site allows it | ✓ | ✓ |
| OpenSky Network | – | ✓ | ✓ |
| Open Glider Network (FLARM) | – | ✓ | ✓ |
| Your own receiver (tar1090 / readsb) | only over https | – | ✓ on your Wi-Fi |

Aircraft are merged by ICAO hex code; the newest position wins and the flight card says which
networks saw it. Routes come from the adsbdb.com route database, photos from Planespotters.net
(credited), weather radar from RainViewer.

Browsers only let a page call another site when that site allows it, so in direct mode some
networks may show "Not reachable". The relay has no such limit. The iOS app calls every
network itself and does not need the relay.

## Base maps

Dark and Light (CARTO), Streets (OpenFreeMap), Satellite (Esri World Imagery), and FAA
VFR Sectional, IFR Low and IFR High charts (US only, not for navigation). The iOS app uses the
same tiles (`ios/Contrail/Map/Basemaps.swift`, `js/basemaps.js`).

## Web app

Nothing to build. Open `contrail/index.html` through any web server, or visit the GitHub Pages
address once this branch is merged into the branch Pages serves.

Settings live in `js/config.js`. Put the relay address in `relayUrl` once it is deployed, or set it
in the page under **Data sources → Relay** (saved in your browser), or add `?relay=https://…` to the
page address.

Hosted on Vercel at **https://contrail-ruddy.vercel.app** (project `contrail`, Root Directory `contrail`).

### Aircraft icons

Each aircraft is drawn with a silhouette that matches its type, to scale: narrow-body, wide-body and
four-engine jets, rear-engine jets, business jets, twin and four-engine turboprops, low and high-wing singles,
helicopters, fighters, drones, gliders, balloons and ground vehicles. The type comes from the ICAO type code
(A320, B77W, C172…), or the ADS-B category when there isn't one. Military aircraft get amber corner brackets, which become a small
amber ring when zoomed out.
The shapes and the type table are generated for both apps by `tools/make_icons.py`; edit that file and run
`python3 contrail/tools/make_icons.py` to change them.

### Country flags

Each aircraft shows the flag of its country of registration from zoom 6.5 in, worked out from its ICAO 24-bit
address block (no lookup needed). Flags hide where they would overlap, so busy airports stay readable. The
flight card, search results and saved and alert lists show the flag too.

- The address blocks are generated for both apps by `tools/make_countries.py` (`js/countries.js` and
  `ios/Contrail/Models/Countries.swift`).
- The web flag images come from [flag-icons](https://github.com/lipis/flag-icons) (MIT licence), packed into
  `img/flags.png` by `tools/make_flags.cjs`: run `npm pack flag-icons`, unpack it, then
  `node contrail/tools/make_flags.cjs <unpacked>/package/flags/4x3`.
- The iOS app draws flag emoji, so it needs no images.

### Saved aircraft and flights

The star opens your saved list. Add a registration (N29981), flight number (UA123 or UAL123) or hex code,
or tap **Save** on any flight. What you type is checked against adsbdb.com's aircraft registry and route
database, then live tracking, so it works for aircraft that aren't flying right now and rejects ones that
don't exist. Saved items are checked about once a minute anywhere in the world through the relay's
`/api/lookup` (adsb.fi), and you get an alert when one takes off or lands. When tracking stops low and
descending, Contrail says it has probably landed. Alerts only arrive while the page or app is open.

### Emergency alerts

The bell above the map controls lists every aircraft in the world squawking 7700 (general emergency),
7600 (radio failure) or 7500 (hijack code), from adsb.fi's open data API, checked every minute.
Tap one to fly to it. Turn on **Notify me** to get a browser notification (web) or a phone notification (iOS)
when a new one appears. Data from [adsb.fi](https://adsb.fi), personal non-commercial use.

## Relay on Vercel

Deployed at **https://contrail-relay.vercel.app** (Vercel project `contrail-relay`, linked to this
repo with Root Directory `contrail/relay`; pushes to `master` deploy production). To set up another copy:

1. In Vercel, **Add New → Project**, import `ugenethehobo/ugenethehobo.github.io`.
2. Set **Root Directory** to `contrail/relay`. Framework preset: **Other**. No build command.
3. Deploy. The relay answers at `https://<project>.vercel.app/api`.
4. Optional: a free OpenSky account raises its limits. Create an API client on opensky-network.org,
   then add `OPENSKY_CLIENT_ID` and `OPENSKY_CLIENT_SECRET` as Vercel environment variables.
5. Optional: an adsb.lol API key (free from https://www.adsb.lol/request) raises adsb.lol's daily quota, which
   also covers flight track history. Add it as the Vercel environment variable `ADSBLOL_API_KEY`.
6. Put the relay address in `js/config.js` (`relayUrl`).

Endpoints: `/api/aircraft?lat=&lon=&dist=&sources=`, `/api/find?q=`, `/api/trace?hex=`, `/api/route?callsign=&lat=&lon=`,
`/api/photo?hex=`, `/api/emergencies`, `/api/lookup?hex=|callsign=|reg=`, `/api/sources`. Responses are cached at Vercel's edge for a few seconds so the
community networks see few calls.

Tests: `cd contrail/relay && npm test`.

## iOS app

1. Open `contrail/ios/Contrail.xcodeproj` in Xcode 16 or newer. Xcode fetches the MapLibre package
   on first open (File → Packages → Resolve Package Versions if it does not).
2. Select the **Contrail** target → **Signing & Capabilities** → choose your Personal Team
   (a free Apple ID works). If Xcode says the bundle ID is taken, change
   `io.github.ugenethehobo.contrail` to anything unique.
3. Pick your iPhone or a simulator and press Run. On a real iPhone with a free account, trust the
   developer under **Settings → General → VPN & Device Management** the first time. Free-account
   builds expire after 7 days; run again from Xcode to renew.

If the project file ever gives trouble, `brew install xcodegen && cd contrail/ios && xcodegen`
rebuilds it from `project.yml`.

### Layout

- `Services/FeedStore.swift`: app state and polling every 3 s
- `Services/FeedClient.swift`, `Services/Parsers.swift`: each network's API and JSON
- `Map/AircraftMapView.swift`: the MapLibre map, glows, trails, tap to select
- `Views/`: search pill, layers panel, flight sheet, data sources, saved aircraft

## Adding a receiver later

Any Raspberry Pi feeder running readsb, dump1090-fa or tar1090 works. In the app, open
**Data sources → Your receiver** and enter its address, for example `http://192.168.1.40/tar1090`.
