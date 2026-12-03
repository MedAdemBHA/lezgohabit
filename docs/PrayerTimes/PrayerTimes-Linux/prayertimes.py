#!/usr/bin/env python3
"""Prayer Times for Linux: tray icon + window with a live countdown to the next prayer.

Linux port of the macOS menu bar app. Data: api.aladhan.com.
Needs Python 3.9+ and GTK 3 (python3-gi). With gir1.2-gtklayershell-0.1 the window
drops down from the top panel; without it, it opens as a normal window.
"""
import datetime as dt
import json
import math
import os
import shutil
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
from zoneinfo import ZoneInfo

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk  # noqa: E402

try:
    gi.require_version("GtkLayerShell", "0.1")
    from gi.repository import GtkLayerShell
except (ValueError, ImportError):
    GtkLayerShell = None

APP_ID = "app.prayertimes.Linux"
APP_NAME = "Prayer Times"
HERE = os.path.dirname(os.path.realpath(__file__))
ICON_FILE = os.path.join(HERE, "icon.svg")
CONFIG_DIR = os.path.join(GLib.get_user_config_dir(), "prayertimes")
SETTINGS_FILE = os.path.join(CONFIG_DIR, "settings.json")
AUTOSTART_FILE = os.path.join(GLib.get_user_config_dir(), "autostart", "prayertimes.desktop")
USER_AGENT = "PrayerTimes-Linux/1.0"

MONASTIR = {"name": "Monastir, Tunisia", "lat": 35.7643, "lon": 10.8113,
            "tz": "Africa/Tunis", "cc": "TN"}
REMINDER_CHOICES = [0, 5, 10, 15, 20, 30]

# key, Arabic name, emoji, is a prayer (Sunrise is shown but isn't one)
ORDER = [
    ("Fajr", "الفجر", "🌄", True),
    ("Sunrise", "الشروق", "🌅", False),
    ("Dhuhr", "الظهر", "☀️", True),
    ("Asr", "العصر", "🌤️", True),
    ("Maghrib", "المغرب", "🌇", True),
    ("Isha", "العشاء", "🌙", True),
]


# ─── Helpers ────────────────────────────────────────────────────────────────

def system_tz():
    try:
        with open("/etc/timezone") as f:
            name = f.read().strip()
            if name:
                return name
    except OSError:
        pass
    try:
        target = os.path.realpath("/etc/localtime")
        if "zoneinfo/" in target:
            return target.split("zoneinfo/", 1)[1]
    except OSError:
        pass
    return "UTC"


def http_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.load(r)


def run_async(work, done):
    """Runs work() in a thread, then done(result, error) on the GTK main loop."""
    def runner():
        try:
            result, error = work(), None
        except Exception as e:  # network, JSON, …
            result, error = None, e
        GLib.idle_add(lambda: done(result, error) and False)
    threading.Thread(target=runner, daemon=True).start()


def distance_km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a["lat"], a["lon"], b["lat"], b["lon"]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371 * 2 * math.asin(math.sqrt(h))


def method_for(loc):
    """18 = Tunisia (Ministry of Religious Affairs). Elsewhere Aladhan picks the nearest method."""
    return 18 if loc.get("cc") == "TN" else None


def fmt_countdown(seconds):
    return f"{seconds // 3600}:{seconds % 3600 // 60:02d}:{seconds % 60:02d}"


def fmt_short(seconds):
    h, m = seconds // 3600, (seconds % 3600 + 59) // 60
    if m == 60:
        h, m = h + 1, 0
    return f"{h}h {m:02d}m" if h else f"{m} min"


class Prayer:
    def __init__(self, key, arabic, emoji, is_prayer, time):
        self.key, self.name, self.arabic, self.emoji = key, key, arabic, emoji
        self.is_prayer, self.time = is_prayer, time
        self.id = f"{key}-{int(time.timestamp())}"


# ─── Settings ───────────────────────────────────────────────────────────────

class Settings(dict):
    DEFAULTS = {"location": MONASTIR, "location_mode": "automatic", "notifications": False,
                "reminder": 0, "muted": ["Sunrise"]}

    def __init__(self):
        super().__init__(self.DEFAULTS)
        try:
            with open(SETTINGS_FILE) as f:
                self.update(json.load(f))
        except (OSError, ValueError):
            pass

    def save(self):
        os.makedirs(CONFIG_DIR, exist_ok=True)
        tmp = SETTINGS_FILE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self, f, ensure_ascii=False, indent=2)
        os.replace(tmp, SETTINGS_FILE)


# ─── Notifications (org.freedesktop.Notifications) + sound ─────────────────

class Notifier:
    def __init__(self, bus):
        self.bus = bus
        self.player = shutil.which("pw-play") or shutil.which("paplay")

    def _sound(self, kind):
        for ext in ("oga", "ogg", "wav", "flac"):
            custom = os.path.join(HERE, "Sounds", f"adhan.{ext}")
            if kind == "prayer" and os.path.exists(custom):
                return custom
        name = "complete.oga" if kind == "prayer" else "message.oga"
        path = os.path.join("/usr/share/sounds/freedesktop/stereo", name)
        return path if os.path.exists(path) else None

    def send(self, title, body, kind="prayer"):
        sound = self._sound(kind)
        hints = {"desktop-entry": GLib.Variant("s", "prayertimes"),
                 "urgency": GLib.Variant("y", 1),
                 "suppress-sound": GLib.Variant("b", bool(sound and self.player))}
        params = GLib.Variant("(susssasa{sv}i)", (APP_NAME, 0, ICON_FILE, title, body, [], hints, -1))
        self.bus.call("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                      "org.freedesktop.Notifications", "Notify", params, None,
                      Gio.DBusCallFlags.NONE, -1, None, None)
        if sound and self.player:
            try:
                subprocess.Popen([self.player, sound], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                pass


# ─── State ──────────────────────────────────────────────────────────────────

class Store:
    def __init__(self, notifier):
        self.s = Settings()
        self.notifier = notifier
        self.today, self.tomorrow = [], []
        self.hijri = ""
        self.loading = False
        self.error = None
        self.loaded_day = ""
        self.last_attempt = None
        self.last_locate = None
        self.locating = False
        self.location_msg = None
        self.fired = set()
        self.listeners = []   # fn(kind) with kind in {"tick", "data"}

    # Basics
    @property
    def loc(self):
        return self.s["location"]

    @property
    def tz(self):
        try:
            return ZoneInfo(self.loc["tz"])
        except Exception:
            return ZoneInfo(system_tz())

    def now(self):
        return dt.datetime.now(self.tz)

    def emit(self, kind):
        for fn in self.listeners:
            fn(kind)

    def start(self):
        self.refresh()
        GLib.timeout_add_seconds(1, self.tick)

    def tick(self):
        now = self.now()
        wall = dt.datetime.now()
        if (now.strftime("%Y-%m-%d") != self.loaded_day and not self.loading
                and (self.last_attempt is None or (wall - self.last_attempt).total_seconds() > 60)):
            self.refresh()
        # Automatic mode: check where we are at launch, then every hour
        if (self.s["location_mode"] == "automatic" and not self.locating
                and (self.last_locate is None or (wall - self.last_locate).total_seconds() > 3600)):
            self.update_automatic_location()
        self.check_notifications(now)
        self.emit("tick")
        return True

    # Loading prayer times
    def refresh(self):
        self.loading = True
        self.last_attempt = dt.datetime.now()
        loc = dict(self.loc)
        tz = self.tz
        today = dt.datetime.now(tz).date()
        tomorrow = today + dt.timedelta(days=1)

        def fetch(day):
            q = {"latitude": loc["lat"], "longitude": loc["lon"], "timezonestring": loc["tz"]}
            if method_for(loc):
                q["method"] = method_for(loc)
            url = f"https://api.aladhan.com/v1/timings/{day:%d-%m-%Y}?{urllib.parse.urlencode(q)}"
            return http_json(url)["data"]

        def done(result, error):
            self.loading = False
            if loc != self.loc:          # location changed while loading
                return
            if error:
                self.error = "Can't reach the prayer-time service. Check your connection and refresh."
            else:
                t, m = result
                self.today = self.make_prayers(t, today, tz)
                self.tomorrow = self.make_prayers(m, tomorrow, tz)
                h = t["date"]["hijri"]
                self.hijri = f"{h['day']} {h['month']['en']} {h['year']} AH"
                if h["month"].get("ar"):
                    self.hijri += f"  ·  {h['day']} {h['month']['ar']}"
                self.loaded_day = today.strftime("%Y-%m-%d")
                self.error = None
            self.emit("data")

        self.emit("data")
        run_async(lambda: (fetch(today), fetch(tomorrow)), done)

    @staticmethod
    def make_prayers(data, day, tz):
        out = []
        for key, arabic, emoji, is_prayer in ORDER:
            raw = data["timings"].get(key, "")[:5]   # "05:42" or "05:42 (CET)"
            try:
                h, m = (int(x) for x in raw.split(":"))
            except ValueError:
                continue
            out.append(Prayer(key, arabic, emoji, is_prayer,
                              dt.datetime(day.year, day.month, day.day, h, m, tzinfo=tz)))
        return out

    # Derived values
    def next_today(self, now):
        return next((p for p in self.today if p.is_prayer and p.time > now), None)

    def next_prayer(self, now):
        return self.next_today(now) or (self.tomorrow[0] if self.tomorrow else None)

    def next_is_tomorrow(self, now):
        return self.next_today(now) is None and bool(self.tomorrow)

    def previous_prayer(self, now):
        past = [p for p in self.today if p.is_prayer and p.time <= now]
        return past[-1] if past else None

    def remaining(self, now):
        nxt = self.next_prayer(now)
        return max(0, math.ceil((nxt.time - now).total_seconds())) if nxt else 0

    def progress(self, now):
        nxt = self.next_prayer(now)
        if not nxt:
            return 0.0
        prev = self.previous_prayer(now)
        start = prev.time if prev else now.replace(hour=0, minute=0, second=0, microsecond=0)
        total = (nxt.time - start).total_seconds()
        return min(1.0, max(0.0, (now - start).total_seconds() / total)) if total > 0 else 0.0

    def state(self, prayer, now):
        nt = self.next_today(now)
        if not self.next_is_tomorrow(now) and nt and prayer.id == nt.id:
            return "next"
        return "past" if prayer.time <= now else "upcoming"

    # Notifications
    def check_notifications(self, now):
        if not self.s["notifications"]:
            return
        minutes = self.s["reminder"]
        muted = set(self.s["muted"])
        for p in self.today + self.tomorrow:
            if p.key in muted:
                continue
            at = p.time.strftime("%H:%M")
            events = [(p.time, "now")]
            if minutes:
                events.append((p.time - dt.timedelta(minutes=minutes), f"before{minutes}"))
            for when, kind in events:
                fid = f"{p.id}-{kind}"
                if fid in self.fired or when > now:
                    continue
                self.fired.add(fid)
                if (now - when).total_seconds() > 300:   # missed (asleep / just launched)
                    continue
                if kind == "now":
                    body = (f"It's time for {p.name} prayer · {at}" if p.is_prayer
                            else f"The sun has risen, Fajr time has ended · {at}")
                    self.notifier.send(f"{p.name} · {p.arabic}", body, "prayer")
                else:
                    self.notifier.send(f"{p.name} in {minutes} min", f"{p.name} · {p.arabic} is at {at}", "reminder")

    def set_notifications(self, on):
        if on and not self.s["notifications"]:
            # Don't replay what already passed today
            now = self.now()
            self.fired |= {f"{p.id}-{k}" for p in self.today + self.tomorrow
                           for k in ("now", f"before{self.s['reminder']}") if p.time <= now}
        self.s["notifications"] = on
        self.s.save()

    def set_reminder(self, minutes):
        self.s["reminder"] = minutes
        self.s.save()

    def toggle_mute(self, key):
        muted = set(self.s["muted"])
        muted.symmetric_difference_update({key})
        self.s["muted"] = sorted(muted)
        self.s.save()
        self.emit("data")

    # Location
    def set_location_mode(self, mode):
        if mode == self.s["location_mode"]:
            return
        self.s["location_mode"] = mode
        self.s.save()
        self.location_msg = None
        if mode == "automatic":
            self.update_automatic_location()
        self.emit("data")

    def update_automatic_location(self):
        if self.s["location_mode"] != "automatic":
            return
        self.locating = True
        self.last_locate = dt.datetime.now()
        self.location_msg = None

        def done(res, err):
            self.locating = False
            if err or not res or res.get("error") or res.get("latitude") is None:
                self.location_msg = f"Couldn't find your location. Showing {self.loc['name']}."
                self.emit("data")
                return
            if self.s["location_mode"] != "automatic":
                return
            new = {"name": ", ".join(x for x in (res.get("city"), res.get("country_name")) if x)
                           or f"{res['latitude']:.3f}, {res['longitude']:.3f}",
                   "lat": float(res["latitude"]), "lon": float(res["longitude"]),
                   "tz": res.get("timezone") or system_tz(), "cc": res.get("country_code")}
            if distance_km(new, self.loc) < 3:   # moved less than 3 km: keep current place
                self.emit("data")
                return
            self.set_location(new)

        self.emit("data")
        run_async(lambda: http_json("https://ipapi.co/json/"), done)

    def search_city(self, query, done):
        def work():
            q = urllib.parse.urlencode({"name": query, "count": 10, "language": "en", "format": "json"})
            res = http_json(f"https://geocoding-api.open-meteo.com/v1/search?{q}")
            seen, out = set(), []
            for r in res.get("results") or []:
                name = ", ".join(x for x in (r.get("name"), r.get("country")) if x)
                detail = r.get("admin1") or ""
                if (name, detail) in seen or not r.get("timezone"):
                    continue
                seen.add((name, detail))
                out.append({"name": name, "detail": detail, "lat": r["latitude"], "lon": r["longitude"],
                            "tz": r["timezone"], "cc": r.get("country_code")})
            return out
        run_async(work, done)

    def choose(self, place):
        place = {k: place[k] for k in ("name", "lat", "lon", "tz", "cc")}
        self.s["location_mode"] = "manual"
        self.location_msg = None
        self.set_location(place)

    def set_location(self, new):
        if new == self.loc:
            self.s.save()
            self.emit("data")
            return
        self.s["location"] = new
        self.s.save()
        self.today, self.tomorrow, self.hijri, self.loaded_day = [], [], "", ""
        self.refresh()


# ─── Tray icon (StatusNotifierItem + com.canonical.dbusmenu over D-Bus) ────

SNI_XML = """
<node>
 <interface name="org.kde.StatusNotifierItem">
  <property name="Category" type="s" access="read"/>
  <property name="Id" type="s" access="read"/>
  <property name="Title" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="WindowId" type="i" access="read"/>
  <property name="IconName" type="s" access="read"/>
  <property name="IconPixmap" type="a(iiay)" access="read"/>
  <property name="IconThemePath" type="s" access="read"/>
  <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
  <property name="ItemIsMenu" type="b" access="read"/>
  <property name="Menu" type="o" access="read"/>
  <method name="Activate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="SecondaryActivate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="ContextMenu"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="Scroll"><arg name="delta" type="i" direction="in"/><arg name="orientation" type="s" direction="in"/></method>
  <signal name="NewTitle"/><signal name="NewIcon"/><signal name="NewToolTip"/>
  <signal name="NewStatus"><arg name="status" type="s"/></signal>
 </interface>
</node>"""

MENU_XML = """
<node>
 <interface name="com.canonical.dbusmenu">
  <property name="Version" type="u" access="read"/>
  <property name="TextDirection" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="IconThemePath" type="as" access="read"/>
  <method name="GetLayout">
   <arg type="i" name="parentId" direction="in"/><arg type="i" name="recursionDepth" direction="in"/>
   <arg type="as" name="propertyNames" direction="in"/>
   <arg type="u" name="revision" direction="out"/><arg type="(ia{sv}av)" name="layout" direction="out"/>
  </method>
  <method name="GetGroupProperties">
   <arg type="ai" name="ids" direction="in"/><arg type="as" name="propertyNames" direction="in"/>
   <arg type="a(ia{sv})" name="properties" direction="out"/>
  </method>
  <method name="GetProperty">
   <arg type="i" name="id" direction="in"/><arg type="s" name="name" direction="in"/>
   <arg type="v" name="value" direction="out"/>
  </method>
  <method name="Event">
   <arg type="i" name="id" direction="in"/><arg type="s" name="eventId" direction="in"/>
   <arg type="v" name="data" direction="in"/><arg type="u" name="timestamp" direction="in"/>
  </method>
  <method name="EventGroup">
   <arg type="a(isvu)" name="events" direction="in"/><arg type="ai" name="idErrors" direction="out"/>
  </method>
  <method name="AboutToShow">
   <arg type="i" name="id" direction="in"/><arg type="b" name="needUpdate" direction="out"/>
  </method>
  <method name="AboutToShowGroup">
   <arg type="ai" name="ids" direction="in"/>
   <arg type="ai" name="updatesNeeded" direction="out"/><arg type="ai" name="idErrors" direction="out"/>
  </method>
  <signal name="ItemsPropertiesUpdated">
   <arg type="a(ia{sv})" name="updatedProps"/><arg type="a(ias)" name="removedProps"/>
  </signal>
  <signal name="LayoutUpdated"><arg type="u" name="revision"/><arg type="i" name="parent"/></signal>
  <signal name="ItemActivationRequested"><arg type="i" name="id"/><arg type="u" name="timestamp"/></signal>
 </interface>
</node>"""

ITEM_PATH, MENU_PATH = "/StatusNotifierItem", "/MenuBar"
ID_OPEN, ID_REFRESH, ID_QUIT = 100, 101, 102


def icon_pixmaps():
    out = []
    for size in (22, 32, 48):
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size(ICON_FILE, size, size)
        except GLib.Error:
            continue
        if not pb.get_has_alpha():
            pb = pb.add_alpha(False, 0, 0, 0)
        w, h, stride, px = pb.get_width(), pb.get_height(), pb.get_rowstride(), pb.get_pixels()
        argb = bytearray()
        for y in range(h):
            row = px[y * stride: y * stride + w * 4]
            for x in range(0, w * 4, 4):
                argb += bytes((row[x + 3], row[x], row[x + 1], row[x + 2]))
        out.append((w, h, bytes(argb)))
    return out


class Tray:
    def __init__(self, bus, store, on_open, on_quit):
        self.bus, self.store, self.on_open, self.on_quit = bus, store, on_open, on_quit
        self.revision = 1
        self.tooltip = ("", "")
        self.items = []          # [(id, props)]
        self.pixmaps = icon_pixmaps()
        installed = os.path.join(GLib.get_user_data_dir(), "icons/hicolor/scalable/apps/prayertimes.svg")
        self.icon_name = "prayertimes" if os.path.exists(installed) else ""

        sni = Gio.DBusNodeInfo.new_for_xml(SNI_XML).interfaces[0]
        menu = Gio.DBusNodeInfo.new_for_xml(MENU_XML).interfaces[0]
        bus.register_object(ITEM_PATH, sni, self._sni_call, self._sni_prop, None)
        bus.register_object(MENU_PATH, menu, self._menu_call, self._menu_prop, None)
        self.bus_name = f"org.kde.StatusNotifierItem-{os.getpid()}-1"
        Gio.bus_own_name_on_connection(bus, self.bus_name, Gio.BusNameOwnerFlags.NONE, None, None)
        # (Re-)register whenever the panel's tray host appears
        Gio.bus_watch_name_on_connection(bus, "org.kde.StatusNotifierWatcher", Gio.BusNameWatcherFlags.NONE,
                                         self._register, None)
        self.last_minute = None
        store.listeners.append(self._on_store)
        self.update(force=True)

    def _register(self, *_):
        self.bus.call("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
                      "RegisterStatusNotifierItem", GLib.Variant("(s)", (self.bus_name,)), None,
                      Gio.DBusCallFlags.NONE, -1, None, None)

    def _signal(self, path, iface, name, params=None):
        try:
            self.bus.emit_signal(None, path, iface, name, params)
        except GLib.Error:
            pass

    # Content
    def _on_store(self, kind):
        self.update(force=(kind == "data"))

    def update(self, force=False):
        st = self.store
        now = st.now()
        minute = now.strftime("%H:%M")
        if not force and minute == self.last_minute:
            return
        self.last_minute = minute
        nxt = st.next_prayer(now)
        if nxt:
            left = fmt_short(st.remaining(now))
            head = f"{nxt.name} in {left}"
            body = f"{nxt.name} {nxt.arabic} at {nxt.time:%H:%M}{' tomorrow' if st.next_is_tomorrow(now) else ''}"
        else:
            head = "Loading…" if st.loading else (st.error or APP_NAME)
            body = ""
        self.tooltip = (head, f"{body}\n{st.loc['name']}".strip())

        items = [(1, {"label": head, "enabled": False})]
        items.append((2, {"type": "separator"}))
        for i, p in enumerate(st.today):
            mark = {"past": "✓ ", "next": "▶ ", "upcoming": "   "}[st.state(p, now)]
            items.append((10 + i, {"label": f"{mark}{p.emoji}  {p.name}   {p.time:%H:%M}", "enabled": False}))
        items.append((3, {"type": "separator"}))
        items += [(ID_OPEN, {"label": f"Open {APP_NAME}"}), (ID_REFRESH, {"label": "Refresh"}),
                  (ID_QUIT, {"label": "Quit"})]
        self.items = items
        self.revision += 1
        self._signal(MENU_PATH, "com.canonical.dbusmenu", "LayoutUpdated", GLib.Variant("(ui)", (self.revision, 0)))
        self._signal(ITEM_PATH, "org.kde.StatusNotifierItem", "NewToolTip")
        self._signal(ITEM_PATH, "org.kde.StatusNotifierItem", "NewTitle")

    # StatusNotifierItem
    def _sni_prop(self, conn, sender, path, iface, prop):
        tip = GLib.Variant("(sa(iiay)ss)", ("", self.pixmaps, self.tooltip[0], self.tooltip[1]))
        values = {
            "Category": GLib.Variant("s", "ApplicationStatus"),
            "Id": GLib.Variant("s", "prayertimes"),
            "Title": GLib.Variant("s", self.tooltip[0] or APP_NAME),
            "Status": GLib.Variant("s", "Active"),
            "WindowId": GLib.Variant("i", 0),
            "IconName": GLib.Variant("s", self.icon_name),
            "IconPixmap": GLib.Variant("a(iiay)", self.pixmaps),
            "IconThemePath": GLib.Variant("s", ""),
            "ToolTip": tip,
            "ItemIsMenu": GLib.Variant("b", False),
            "Menu": GLib.Variant("o", MENU_PATH),
        }
        return values.get(prop)

    def _sni_call(self, conn, sender, path, iface, method, params, invocation):
        if method in ("Activate", "SecondaryActivate"):
            x, y = params.unpack()
            GLib.idle_add(lambda: self.on_open(toggle=True, at=(x, y)) and False)
        invocation.return_value(None)

    # dbusmenu
    def _menu_prop(self, conn, sender, path, iface, prop):
        return {"Version": GLib.Variant("u", 3), "TextDirection": GLib.Variant("s", "ltr"),
                "Status": GLib.Variant("s", "normal"), "IconThemePath": GLib.Variant("as", [])}.get(prop)

    @staticmethod
    def _props(props):
        out = {}
        for k, v in props.items():
            out[k] = GLib.Variant("b" if isinstance(v, bool) else "s", v)
        return out

    def _layout(self):
        children = [GLib.Variant("(ia{sv}av)", (i, self._props(p), [])) for i, p in self.items]
        return GLib.Variant("(ia{sv}av)", (0, {"children-display": GLib.Variant("s", "submenu")}, children))

    def _menu_call(self, conn, sender, path, iface, method, params, invocation):
        if method == "GetLayout":
            layout = self._layout()
            invocation.return_value(GLib.Variant.new_tuple(GLib.Variant("u", self.revision), layout))
        elif method == "GetGroupProperties":
            ids = set(params.unpack()[0])
            rows = [(i, self._props(p)) for i, p in self.items if not ids or i in ids]
            invocation.return_value(GLib.Variant("(a(ia{sv}))", (rows,)))
        elif method == "GetProperty":
            item_id, name = params.unpack()
            props = dict(self.items).get(item_id, {})
            value = props.get(name, "")
            invocation.return_value(GLib.Variant("(v)", (GLib.Variant("b" if isinstance(value, bool) else "s", value),)))
        elif method == "Event":
            item_id, event = params.unpack()[:2]
            if event == "clicked":
                self._clicked(item_id)
            invocation.return_value(None)
        elif method == "EventGroup":
            for item_id, event, _data, _ts in params.unpack()[0]:
                if event == "clicked":
                    self._clicked(item_id)
            invocation.return_value(GLib.Variant("(ai)", ([],)))
        elif method == "AboutToShow":
            invocation.return_value(GLib.Variant("(b)", (False,)))
        elif method == "AboutToShowGroup":
            invocation.return_value(GLib.Variant("(aiai)", ([], [])))
        else:
            invocation.return_value(None)

    def _clicked(self, item_id):
        if item_id == ID_OPEN:
            GLib.idle_add(lambda: self.on_open() and False)
        elif item_id == ID_REFRESH:
            GLib.idle_add(lambda: self.store.refresh() and False)
        elif item_id == ID_QUIT:
            GLib.idle_add(lambda: self.on_quit() and False)


# ─── Window (drops down from the top panel when layer-shell is available) ──

CSS = b"""
.pt-window { background: transparent; }
.pt-surface {
  background-color: @theme_bg_color;
  border-radius: 14px;
  border: 1px solid alpha(@theme_fg_color, .14);
}
.pt-plain { border-radius: 0; border: none; }
.pt-card { background-color: alpha(@theme_fg_color, .06); border-radius: 12px; padding: 14px 16px; }
.pt-list { background-color: alpha(@theme_fg_color, .04); border-radius: 12px; }
.pt-list row { padding: 0; }
.pt-dim { opacity: .65; }
.pt-small { font-size: 11px; }
.pt-date { font-weight: 700; }
.next-label { font-size: 11px; font-weight: 700; letter-spacing: 1px; opacity: .7; }
.next-name { font-size: 19px; font-weight: 800; }
.countdown { font-size: 34px; font-weight: 800; font-feature-settings: "tnum"; }
.prayer-row { padding: 7px 10px; border-radius: 10px; }
.prayer-row.past { opacity: .45; }
.prayer-row.next { background-color: alpha(@theme_selected_bg_color, .25); }
.prayer-row.next .p-name { font-weight: 800; }
.p-time { font-feature-settings: "tnum"; font-weight: 600; }
.p-emoji { font-size: 16px; }
.pt-error { color: @error_color; }
"""

WIDTH = 360


def autostart_enabled():
    return os.path.exists(AUTOSTART_FILE)


def set_autostart(on):
    if on:
        os.makedirs(os.path.dirname(AUTOSTART_FILE), exist_ok=True)
        with open(AUTOSTART_FILE, "w") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Prayer Times\n"
                    f"Exec={sys.executable} {os.path.realpath(__file__)} --hidden\n"
                    f"Icon={ICON_FILE}\nX-GNOME-Autostart-enabled=true\nNoDisplay=false\n")
    elif autostart_enabled():
        os.remove(AUTOSTART_FILE)


def label(text="", classes=(), xalign=0.0, **kw):
    lb = Gtk.Label(label=text, xalign=xalign, **kw)
    for c in classes:
        lb.get_style_context().add_class(c)
    return lb


def add_class(widget, *classes):
    for c in classes:
        widget.get_style_context().add_class(c)
    return widget


def setting_row(title, subtitle, control):
    row = Gtk.Box(spacing=10, margin_top=8, margin_bottom=8, margin_start=12, margin_end=12)
    texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, hexpand=True, valign=Gtk.Align.CENTER)
    texts.pack_start(label(title), False, False, 0)
    if subtitle:
        texts.pack_start(label(subtitle, ("pt-dim", "pt-small"), wrap=True), False, False, 0)
    row.pack_start(texts, True, True, 0)
    control.set_valign(Gtk.Align.CENTER)
    row.pack_end(control, False, False, 0)
    return row


class Window(Gtk.ApplicationWindow):
    def __init__(self, app, store):
        super().__init__(application=app, title=APP_NAME)
        self.store = store
        self.rows = []
        self.shown_ids = None
        self.layer = GtkLayerShell is not None and GtkLayerShell.is_supported()
        self.set_default_size(WIDTH, -1)
        self.set_resizable(False)
        self.set_icon_from_file(ICON_FILE)
        self.connect("delete-event", lambda *_: self.hide() or True)   # closing keeps the tray running
        self.connect("key-press-event", self._on_key)

        if self.layer:
            # Rounded floating panel under the top bar, like the macOS popover
            visual = self.get_screen().get_rgba_visual()
            if visual:
                self.set_visual(visual)
            self.set_app_paintable(True)
            add_class(self, "pt-window")
            GtkLayerShell.init_for_window(self)
            GtkLayerShell.set_namespace(self, "prayertimes")
            GtkLayerShell.set_layer(self, GtkLayerShell.Layer.TOP)
            GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, True)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, 6)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.RIGHT, 8)
            self.shown_at = 0.0
            self.connect("map", self._on_map)
            self.connect("focus-out-event", self._on_focus_out)
        else:
            header = Gtk.HeaderBar(show_close_button=True, title=APP_NAME)
            self.set_titlebar(header)

        surface = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12,
                          margin_top=12, margin_bottom=14, margin_start=14, margin_end=14)
        outer = Gtk.Box()
        add_class(outer, "pt-surface")
        if not self.layer:
            add_class(outer, "pt-plain")
        outer.pack_start(surface, True, True, 0)
        if self.layer:
            # leave room so the rounded border isn't clipped
            frame = Gtk.Box(margin_top=1, margin_bottom=1, margin_start=1, margin_end=1)
            frame.pack_start(outer, True, True, 0)
            self.add(frame)
        else:
            self.add(outer)

        # Top: city button · refresh
        top = Gtk.Box(spacing=6)
        self.loc_button = Gtk.MenuButton(relief=Gtk.ReliefStyle.NONE)
        self.loc_label = label(ellipsize=3)   # Pango.EllipsizeMode.END
        self.loc_label.set_max_width_chars(28)
        btn_box = Gtk.Box(spacing=4)
        btn_box.pack_start(self.loc_label, False, False, 0)
        btn_box.pack_start(Gtk.Image.new_from_icon_name("pan-down-symbolic", Gtk.IconSize.BUTTON), False, False, 0)
        self.loc_button.add(btn_box)
        self.loc_button.set_popover(self._location_popover())
        top.pack_start(self.loc_button, False, False, 0)
        refresh = Gtk.Button.new_from_icon_name("view-refresh-symbolic", Gtk.IconSize.BUTTON)
        refresh.set_relief(Gtk.ReliefStyle.NONE)
        refresh.set_tooltip_text("Refresh")
        refresh.connect("clicked", lambda *_: store.refresh())
        top.pack_end(refresh, False, False, 0)
        surface.pack_start(top, False, False, 0)

        dates = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, margin_start=4)
        self.date_label = label(classes=("pt-date",))
        self.hijri_label = label(classes=("pt-dim", "pt-small"))
        dates.pack_start(self.date_label, False, False, 0)
        dates.pack_start(self.hijri_label, False, False, 0)
        surface.pack_start(dates, False, False, 0)

        # Next prayer card
        card = add_class(Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4), "pt-card")
        self.next_label = label(classes=("next-label",))
        self.next_name = label(classes=("next-name",))
        self.countdown = label(classes=("countdown",))
        self.progress = Gtk.ProgressBar(margin_top=4)
        for w in (self.next_label, self.next_name, self.countdown, self.progress):
            card.pack_start(w, False, False, 0)
        surface.pack_start(card, False, False, 0)

        self.error_label = label(classes=("pt-error",), wrap=True, no_show_all=True)
        surface.pack_start(self.error_label, False, False, 0)

        self.list = add_class(Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                                      margin_top=0), "pt-list")
        self.list.set_border_width(4)
        surface.pack_start(self.list, False, False, 0)

        # Settings
        settings = add_class(Gtk.Box(orientation=Gtk.Orientation.VERTICAL), "pt-list")
        self.notif_switch = Gtk.Switch(active=store.s["notifications"])
        self.notif_switch.connect("notify::active", lambda sw, _: store.set_notifications(sw.get_active()))
        settings.pack_start(setting_row("Notifications", "A banner and sound at each prayer", self.notif_switch),
                            False, False, 0)

        self.reminder = Gtk.ComboBoxText()
        self.reminder.append_text("At prayer time")
        for m in REMINDER_CHOICES[1:]:
            self.reminder.append_text(f"+ {m} min before")
        current = store.s["reminder"]
        self.reminder.set_active(REMINDER_CHOICES.index(current) if current in REMINDER_CHOICES else 0)
        self.reminder.connect("changed", lambda c: store.set_reminder(REMINDER_CHOICES[c.get_active()]))
        settings.pack_start(setting_row("Reminder", None, self.reminder), False, False, 0)

        test = Gtk.Button(label="Send test")
        test.connect("clicked", lambda *_: store.notifier.send(APP_NAME, "Notifications are working ✅"))
        settings.pack_start(setting_row("Test notification", None, test), False, False, 0)

        login = Gtk.Switch(active=autostart_enabled())
        login.connect("notify::active", lambda sw, _: set_autostart(sw.get_active()))
        settings.pack_start(setting_row("Open at login", "Starts quietly in the tray", login), False, False, 0)
        surface.pack_start(settings, False, False, 0)

        bottom = Gtk.Box(spacing=6)
        self.method_label = label(classes=("pt-dim", "pt-small"), wrap=True)
        bottom.pack_start(self.method_label, True, True, 0)
        quit_btn = Gtk.Button(label="Quit", relief=Gtk.ReliefStyle.NONE, valign=Gtk.Align.CENTER)
        quit_btn.connect("clicked", lambda *_: app.quit_app())
        bottom.pack_end(quit_btn, False, False, 0)
        surface.pack_start(bottom, False, False, 0)

        store.listeners.append(self._on_store)
        self._on_store("data")

    # Showing / hiding
    def place(self, at=None):
        """Under the tray icon when the panel tells us where it was clicked, else top-right."""
        if not self.layer:
            return
        x = at[0] if at else 0
        if x > 0:
            mon = self.get_display().get_monitor_at_point(at[0], max(at[1], 1)).get_geometry()
            left = min(max(8, x - mon.x - WIDTH // 2), mon.width - WIDTH - 8)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, False)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.LEFT, True)
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.LEFT, left)
        else:
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.LEFT, False)
            GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.RIGHT, True)

    def _menus_open(self):
        return self.loc_button.get_popover().get_visible() or self.reminder.get_property("popup-shown")

    def _on_map(self, *_):
        self.shown_at = time.monotonic()

    def _on_focus_out(self, *_):
        # Click outside closes it, like a menu bar popover (ignore our own dropdowns).
        # COSMIC briefly gives focus and takes it back right after the panel appears: ignore that.
        if time.monotonic() - self.shown_at < 1.0:
            return False

        def check():
            if not self.is_active() and not self._menus_open():
                self.hide()
            return False
        GLib.timeout_add(200, check)
        return False

    def _on_key(self, _w, event):
        if event.keyval == Gdk.KEY_Escape and not self._menus_open():
            self.hide()
            return True
        return False

    # Location popover
    def _location_popover(self):
        st = self.store
        pop = Gtk.Popover()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin_top=10, margin_bottom=10,
                      margin_start=10, margin_end=10, width_request=290)
        self.auto_radio = Gtk.RadioButton.new_with_label(None, "Automatic (approximate, from your connection)")
        self.manual_radio = Gtk.RadioButton.new_with_label_from_widget(self.auto_radio, "Choose city")
        (self.auto_radio if st.s["location_mode"] == "automatic" else self.manual_radio).set_active(True)
        self.auto_radio.connect("toggled", lambda b: b.get_active() and st.set_location_mode("automatic"))
        self.manual_radio.connect("toggled", lambda b: b.get_active() and st.set_location_mode("manual"))
        box.pack_start(self.auto_radio, False, False, 0)
        box.pack_start(self.manual_radio, False, False, 0)

        self.search = Gtk.SearchEntry(placeholder_text="Type a city, press Enter")
        self.search.connect("activate", self._on_search)
        box.pack_start(self.search, False, False, 0)
        self.results = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE, no_show_all=True)
        add_class(self.results, "pt-list")
        self.results.connect("row-activated", lambda _l, row: self._choose(row.place))
        box.pack_start(self.results, False, False, 0)
        self.loc_msg = label(classes=("pt-dim", "pt-small"), wrap=True, no_show_all=True)
        box.pack_start(self.loc_msg, False, False, 0)
        box.show_all()
        pop.add(box)
        pop.connect("show", lambda *_: self.search.grab_focus())
        return pop

    def _on_search(self, entry):
        query = entry.get_text().strip()
        if not query:
            return
        self._show_loc_msg("Searching…")

        def done(places, err):
            for child in self.results.get_children():
                self.results.remove(child)
            if err:
                self._show_loc_msg("Can't reach the city search. Check your connection.")
            elif not places:
                self._show_loc_msg(f"No city found for “{query}”.")
            else:
                self._show_loc_msg(None)
            for p in places or []:
                row = Gtk.ListBoxRow()
                row.place = p
                b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, margin_top=6, margin_bottom=6,
                            margin_start=10, margin_end=10)
                b.pack_start(label(p["name"]), False, False, 0)
                if p["detail"]:
                    b.pack_start(label(p["detail"], ("pt-dim", "pt-small")), False, False, 0)
                row.add(b)
                row.show_all()
                self.results.add(row)
            self.results.set_visible(bool(places))
        self.store.search_city(query, done)

    def _choose(self, place):
        self.manual_radio.set_active(True)
        self.store.choose(place)
        self.search.set_text("")
        for child in self.results.get_children():
            self.results.remove(child)
        self.results.set_visible(False)
        self.loc_button.get_popover().popdown()

    def _show_loc_msg(self, text):
        self.loc_msg.set_text(text or "")
        self.loc_msg.set_visible(bool(text))

    # Updates
    def _on_store(self, kind):
        st = self.store
        now = st.now()
        if kind == "data":
            name = st.loc["name"] + (" · locating…" if st.locating else "")
            self.loc_label.set_text(f"📍 {name}")
            self.hijri_label.set_text(st.hijri)
            self.error_label.set_text(st.error or "")
            self.error_label.set_visible(bool(st.error))
            method = "Tunisian Ministry (method 18)" if method_for(st.loc) else "nearest local method"
            self.method_label.set_text(f"{method} · aladhan.com")
            if st.location_msg:
                self._show_loc_msg(st.location_msg)
            self._build_rows()
        self.date_label.set_text(now.strftime("%A %-d %B %Y"))

        nxt = st.next_prayer(now)
        if nxt:
            when = "TOMORROW · NEXT" if st.next_is_tomorrow(now) else "NEXT PRAYER"
            self.next_label.set_text(f"{when} · {nxt.time:%H:%M}")
            self.next_name.set_text(f"{nxt.emoji}  {nxt.name}  ·  {nxt.arabic}")
            self.countdown.set_text(fmt_countdown(st.remaining(now)))
            self.progress.set_fraction(st.progress(now))
        else:
            self.next_label.set_text("NEXT PRAYER")
            self.next_name.set_text("Loading…" if st.loading else "—")
            self.countdown.set_text("–:––:––")
            self.progress.set_fraction(0)

        for prayer, row in self.rows:
            state = st.state(prayer, now)
            ctx = row.get_style_context()
            for c in ("past", "next", "upcoming"):
                (ctx.add_class if c == state else ctx.remove_class)(c)

    def _build_rows(self):
        st = self.store
        muted = set(st.s["muted"])
        key = (tuple(p.id for p in st.today), tuple(sorted(muted)))
        if key == self.shown_ids:
            return
        self.shown_ids = key
        for child in self.list.get_children():
            self.list.remove(child)
        self.rows = []
        for p in st.today:
            row = add_class(Gtk.Box(spacing=10), "prayer-row")
            row.pack_start(label(p.emoji, ("p-emoji",)), False, False, 0)
            names = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            names.pack_start(label(p.name, ("p-name",)), False, False, 0)
            names.pack_start(label(p.arabic, ("pt-dim", "pt-small")), False, False, 0)
            row.pack_start(names, True, True, 0)
            is_muted = p.key in muted
            bell = Gtk.Button.new_from_icon_name(
                "notifications-disabled-symbolic" if is_muted else "alarm-symbolic", Gtk.IconSize.BUTTON)
            bell.set_relief(Gtk.ReliefStyle.NONE)
            bell.set_valign(Gtk.Align.CENTER)
            bell.set_tooltip_text("Unmute" if is_muted else "Mute this prayer")
            if is_muted:
                add_class(bell, "pt-dim")
            bell.connect("clicked", lambda _b, k=p.key: st.toggle_mute(k))
            row.pack_end(bell, False, False, 0)
            row.pack_end(label(p.time.strftime("%H:%M"), ("p-time",)), False, False, 0)
            self.list.pack_start(row, False, False, 0)
            self.rows.append((p, row))
        self.list.show_all()


# ─── App ────────────────────────────────────────────────────────────────────

class App(Gtk.Application):
    def __init__(self, start_hidden):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.FLAGS_NONE)
        self.start_hidden = start_hidden
        self.window = None
        self.store = None
        self.tray = None

    def do_startup(self):
        Gtk.Application.do_startup(self)
        self.hold()   # keep running in the tray when the window is closed
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        self.store = Store(Notifier(bus))
        self.window = Window(self, self.store)
        try:
            self.tray = Tray(bus, self.store, self.open_window, self.quit_app)
        except GLib.Error as e:
            print(f"Tray icon unavailable: {e.message}", file=sys.stderr)
            self.start_hidden = False
        self.store.start()

    def do_activate(self):
        if self.start_hidden:
            self.start_hidden = False   # later launches open the window
            return
        self.open_window()

    def open_window(self, toggle=False, at=None):
        w = self.window
        if toggle and w.get_visible():
            w.hide()
            return
        w.place(at)
        w.show_all()
        w.present()

    def quit_app(self):
        self.release()
        self.quit()


def main():
    hidden = "--hidden" in sys.argv[1:]
    return App(hidden).run([sys.argv[0]])


if __name__ == "__main__":
    sys.exit(main())
