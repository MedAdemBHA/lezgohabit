#!/bin/bash
# Installs Prayer Times for the current user (no sudo): app menu entry, icon and `prayertimes` command.
set -euo pipefail
cd "$(dirname "$0")"

python3 - <<'EOF' || { echo "❌ Needs GTK 3 for Python:  sudo apt install python3-gi gir1.2-gtk-3.0"; exit 1; }
import gi; gi.require_version("Gtk", "3.0")
from gi.repository import Gtk
EOF
python3 -c 'import gi; gi.require_version("GtkLayerShell", "0.1")' 2>/dev/null || \
  echo "ℹ️  For the drop-down panel under the top bar:  sudo apt install gir1.2-gtklayershell-0.1"

DEST="$HOME/.local/share/prayertimes"
mkdir -p "$DEST" "$HOME/.local/bin" "$HOME/.local/share/applications" \
         "$HOME/.local/share/icons/hicolor/scalable/apps"

cp prayertimes.py icon.svg "$DEST/"
chmod +x "$DEST/prayertimes.py"
if [ -d Sounds ]; then mkdir -p "$DEST/Sounds"; cp Sounds/* "$DEST/Sounds/" 2>/dev/null || true; fi
cp icon.svg "$HOME/.local/share/icons/hicolor/scalable/apps/prayertimes.svg"
ln -sf "$DEST/prayertimes.py" "$HOME/.local/bin/prayertimes"

cat > "$HOME/.local/share/applications/prayertimes.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Prayer Times
Comment=Countdown to the next prayer, with notifications
Exec=python3 $DEST/prayertimes.py
Icon=prayertimes
Categories=Utility;
StartupNotify=true
EOF

# Point an existing "Open at login" entry at the installed copy
if [ -f "$HOME/.config/autostart/prayertimes.desktop" ]; then
  sed -i "s|^Exec=.*|Exec=python3 $DEST/prayertimes.py --hidden|" "$HOME/.config/autostart/prayertimes.desktop"
fi

update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true

echo "✅ Installed. Open \"Prayer Times\" from the app launcher, or run: prayertimes"
