# PierVis

A macOS menu bar app for the ocean at Scripps Pier: tides, local weather and
the live underwater pier camera. Each tab has deeper popovers one click away.

<p>
  <img src="docs/screenshots/tides.png" width="300" alt="Tides tab">
  <img src="docs/screenshots/weather.png" width="300" alt="Weather tab">
  <img src="docs/screenshots/cam.png" width="300" alt="Pier Cam tab">
</p>

## Menu bar

The menu bar item changes with the selected tab:

| Tides | Weather | Pier Cam |
| --- | --- | --- |
| <img src="docs/screenshots/menubar-tides.png" height="28" alt="Tide height and direction"> | <img src="docs/screenshots/menubar-weather.png" height="28" alt="Current temperature"> | <img src="docs/screenshots/menubar-cam.png" height="28" alt="Underwater visibility"> |
| Current tide height and whether it is rising or falling | Current temperature and conditions | A pier tinted by water clarity, with the visibility in feet |

Click it to open the popover. The gear menu (bottom right) has imperial or
metric units, Visibility Notification, Save Images To, Launch at Login and
Quit.

## Tides

<img src="docs/screenshots/tides.png" width="380" alt="Tides tab" align="right">

Tides come from the NOAA tide station nearest your location. Without location
access, the app falls back to Scripps Pier in La Jolla.

- **Now and next:** the current height, and the next high or low with a
  countdown.
- **Tide curve:** about 30 hours of predictions. Highs and lows are labelled,
  and a dot marks the present.
- **Upcoming:** the next four highs and lows.
- **Station line:** the station, its distance from you, and the water
  temperature.

<br clear="right">

### Moon phase

The header shows tonight's moon: a real lunar photo shaded for the phase, with
the percent lit. Hover for the next full or new moon. Click it to open an
explainer that covers:

- the next four phases
- an orbit diagram showing why phases happen
- how the Moon's pull raises tidal bulges
- spring vs. neap tides, with where we are in the cycle now
- king tides

<img src="docs/screenshots/moon.png" width="380" alt="Moon phase explainer">

### Water temperature

The temperature comes from the nearest NOAA sensor within 60 km, or Open-Meteo's
marine model where there is no sensor. Click it for a history chart. The
ranges are 24 h, 7 days, 30 days, or a year of daily low–high. Hover the
chart for exact readings.

<img src="docs/screenshots/water-temp.png" width="380" alt="Water temperature history">

## Weather

<img src="docs/screenshots/weather.png" width="380" alt="Weather tab" align="right">

Current conditions come from the nearest NWS observation station. Outside the
US, or when the observation is stale, the app uses the Open-Meteo model. The
popover takes on a sky tint that matches the conditions.

- **Hero:** temperature, conditions, and today's high and low. When rain is
  falling or likely within 4 hours, the hero becomes a **radar card** instead:
  an interactive Apple Map (scroll to pan, pinch or +/− to zoom) with the last
  ~2 hours of RainViewer radar, which you can play back.
- **Next 24 hours:** temperature with highs and lows marked, hourly condition
  icons, and rain as a striped blue curve. Hover the rain curve to see the
  rate for that hour.
- **Tiles:** sunrise/sunset, pressure, UV, wind, humidity and visibility.
  Most tiles open a detail popover (below).
- **8-day forecast:** click any day for its hourly detail.
- **Alerts:** active NWS alerts appear as cards.

<br clear="right">

### Day detail

Click a day in the 8-day forecast to see:

- hourly temperature with high and low dots
- the rain curve, with the rate on hover
- wind arrows and speeds along the bottom
- rain, wind, UV, humidity and sun stats
- the NWS day and night forecast text

<img src="docs/screenshots/day.png" width="640" alt="Day detail popover">

### Tile popovers

| | |
| --- | --- |
| <img src="docs/screenshots/sun.png" width="340" alt="Day and night map"> | **Sunrise / sunset.** A live day/night map of the Earth, shaded by the real Sun position: NASA Blue Marble by day and Black Marble city lights at night. It shows where you are and where the Sun is overhead. Below the map are sunrise, sunset, first and last light, day length and its change since yesterday, solar noon and golden hour. |
| <img src="docs/screenshots/pressure.png" width="340" alt="Pressure history"> | **Pressure.** Sea-level pressure over 24 h, 3 days or 7 days, with a dashed forecast, the low and high, and the 24-hour change. |
| <img src="docs/screenshots/uv.png" width="340" alt="UV history"> | **UV index.** Hourly UV as bars coloured by the WHO scale, with today's peak, when UV is 3 or higher, and protection advice. |
| <img src="docs/screenshots/wind.png" width="340" alt="Wind history"> | **Wind.** A compass for the current direction and the Beaufort description. The chart shows hourly speed with a gust band and direction arrows, plus the average, the strongest gust and the prevailing direction. |
| <img src="docs/screenshots/air-visibility.png" width="340" alt="Visibility history"> | **Visibility.** How far you can see through the air, hourly, with fog and haze bands shaded. If fog is forecast, the popover shows when it's next possible. |

Each chart shows past hours plus the forecast ahead (dashed). Hover any point
for its value. History data comes from Open-Meteo.

## Pier Cam

<img src="docs/screenshots/cam.png" width="380" alt="Pier Cam tab" align="right">

This is the live Scripps Pier underwater camera from
https://coollab.ucsd.edu/pierviz/. The stream only loads while the popover is
open.

- **Save a still or record video:** hover the video for two buttons. The
  camera saves a full-resolution frame (the player's native frame, e.g.
  1920×1080) as a PNG. The video button records the feed to an H.264 MP4 at
  full resolution. A red **REC** timer shows in the corner while recording;
  click the button again to stop. Recordings stop on their own after 5
  minutes, or when the popover closes; whatever was recorded is kept.
  Files go to Downloads, or to another folder set in the gear menu's
  **Save Images To**.
- **Underwater visibility:** an estimate in feet, with a clarity rating and
  a likely range. A closed eye means it's too dark to estimate.
- **Visibility history:** hourly reports from
  [lajollaviz.com](https://haraschax.github.io/underwaterviz/visibility.json)
  over the last Day, Week, Month or 3 Months. **Hover a point** and the video
  swaps to that hour's camera snapshot.
- **Visibility Notification:** in the gear menu, choose 20, 25 or 30+ feet to
  get a notification when a background reading reaches that visibility. It
  fires at most once a day, and clicking it opens the Pier Cam.

<br clear="right">

### How the visibility estimate works

The estimate samples a short burst of frames from the player and runs a small
learned model: ridge regression on Apple Vision's image feature print, trained
on labelled screenshots. Typical error is about ±5 ft on held-out labels.

Readings are taken each time the tab opens. During daylight, a hidden player
window also takes one every 2 hours in the background.

To retrain the model, run `tools/train_visibility.sh [folder]`, then rebuild.
The default folder is `~/Downloads/pier training`, and each file is named by
its visibility in feet, e.g. `15 (3).png`.

The observation slider is commented out in `PierCamView.swift` for now. When
enabled, it saves your observation with the current frame, and those
observations are included in training automatically.

Everything is stored in `~/Library/Application Support/PierVis/visibility/`:
`readings.jsonl`, `observations.jsonl` and `frames/`.

Snapshots shown when you hover the history chart are cached in memory and in
`~/Library/Caches/local.piervis.PierViz`.

## Project layout

    PierViz.xcodeproj        Xcode project (folders below sync automatically:
                             new files in PierViz/ join the app target)
    PierViz/
      App/                   entry point, app delegate (menu bar + popover), tabs
      Tides/                 NOAA client, tide store, tide chart, moon, water temp
      Weather/               NWS + Open-Meteo client and store, weather tab,
                             charts, tile and day popovers, day/night map
        Radar/               RainViewer frames, tile overlay, map view, radar card
      PierCam/               cam player, still capture, video recorder,
                             visibility estimator,
                             model + weights, log, visibility history
      Shared/                units, location, glass styling, menu bar icons,
                             anchored popovers
    Config/                  Info.plist keys and entitlements
    docs/screenshots/        images used in this README
    tools/                   visibility-model training, moon image processing,
                             app icon generator (make_app_icon.py)
    legacy/                  older Playwright frame-grabber, not used

## Build

Open `PierViz.xcodeproj` in Xcode (26+) and run the PierViz scheme, or from a
terminal:

    ./build_app.sh            # Release build -> build/PierVis.app
    ./build_app.sh --install  # also copies to /Applications and launches it

The app is signed "to run locally" (ad-hoc). To give it a stable signature,
choose your team under Signing & Capabilities. Otherwise macOS re-asks for
location access after each rebuild.

## Data sources

- Tides and water temperature: [NOAA CO-OPS](https://tidesandcurrents.noaa.gov/)
- Weather observations, forecasts and alerts: [National Weather Service](https://www.weather.gov/)
- Model data and history: [Open-Meteo](https://open-meteo.com/)
- Radar: [RainViewer](https://www.rainviewer.com/)
- Earth imagery: NASA Blue Marble and Black Marble (public domain)
- Pier camera: [Scripps Pier cam](https://coollab.ucsd.edu/pierviz/)
- Visibility history and snapshots: [lajollaviz.com](https://lajollaviz.com)
