# Prayer Times (Linux)

Linux version of the macOS menu bar app. A tray icon whose tooltip and menu show
the next prayer (e.g. `Asr in 1h 23m`) and today's times, plus a window with
the Gregorian and Hijri date, all prayer times (past ones dimmed, next one
highlighted) and a live `H:MM:SS` countdown with a progress bar.

Data: Aladhan public API (api.aladhan.com).

## Run / install

Needs Python 3.9+ and GTK 3 (`python3-gi`, already there on Pop!_OS / Ubuntu).
For the window to drop down from the top panel like the macOS popover, also install
layer-shell support (Wayland: COSMIC, KDE, Sway, Hyprland…):

    sudo apt install gir1.2-gtklayershell-0.1

Without it the app opens as a normal window. In panel mode, Escape or a click
outside closes it.

    ./prayertimes.py          # try it in place
    ./install.sh              # install for your user: app launcher entry + `prayertimes` command

Closing the window keeps the app in the tray. Quit from the tray menu.
Turn on **Open at login** in the window to start it in the tray after every login.

Tray: works on desktops with a StatusNotifierItem tray (COSMIC, KDE, XFCE, Cinnamon,
GNOME with the AppIndicator extension). Panels show the icon only, so the countdown
is in the tooltip and menu, and in full in the window.

## Notifications
Turn on **Notifications** in the window. You get a banner and a sound at each prayer
time, plus an optional reminder 5–30 minutes before. Click the bell on any row to mute
that prayer; Sunrise is muted by default. "Send test" checks banners and sound.
The app must be running (it lives in the tray) for notifications to fire.

Custom sound: put `adhan.oga` (or `.ogg`, `.wav`, `.flac`) in a `Sounds/` folder next
to `prayertimes.py`, then re-run `./install.sh`.

## Location
Click the city name at the top of the window:

- **Automatic** (default): approximate location from your internet connection
  (ipapi.co), checked at launch and every hour. It can be off by a city, so
  pick your city for exact times.
- **Choose city**: type a city, press Enter, pick it from the results (Open-Meteo geocoding).

In Tunisia the app uses method 18 (Ministry of Religious Affairs). In other countries
Aladhan picks the calculation method nearest to the coordinates.

Settings are saved in `~/.config/prayertimes/settings.json`.
