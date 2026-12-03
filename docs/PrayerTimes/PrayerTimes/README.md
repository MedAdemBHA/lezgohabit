# Prayer Times (macOS menu bar)

Shows a live countdown to the next prayer in the menu bar, e.g. `🌙 Asr 1:23:45`.
Click it to see today's date (Gregorian + Hijri), all prayer times, which ones
have passed, and a glass card for the next prayer that lights up on hover.

Data: Aladhan public API (api.aladhan.com), for your current or chosen city.

## Build & run (macOS 13 Ventura or later)

    cd PrayerTimes
    ./build.sh
    open PrayerTimes.app

Move it to /Applications and tick "Open at login" in the popup to keep it
pinned in your menu bar after every restart.

## Notifications
Tick **Notifications** in the popup and allow them when macOS asks. You get a
banner at each prayer time, plus an optional reminder 5–30 minutes before
(menu next to the checkbox). Click the bell on any row to mute that prayer;
Sunrise is muted by default. "Send test" checks that banners come through.

If nothing appears, open System Settings → Notifications → Prayer Times and
make sure "Allow notifications" is on and the style is Banners or Alerts.

Custom sound: put a sound named `adhan.caf` (or `.aiff` / `.wav`, 30 seconds
max) in a `Sounds/` folder next to `build.sh`, then rebuild.

## Location
Click the city name at the top of the popup:

- **Automatic** (default): uses your Mac's location, checked at launch and
  every hour. macOS asks for permission the first time. If you refuse, the app
  keeps the last city it had (Monastir at first).
- **Choose city**: type a city, press Return, and pick it from the results.

In Tunisia the app uses method 18 (Ministry of Religious Affairs). In other
countries Aladhan picks the calculation method nearest to the coordinates.
Times and notifications switch to the new city right away.
