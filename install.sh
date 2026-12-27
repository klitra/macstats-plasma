#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$REPO_DIR/package"
PLUGIN_ID="com.klitra.macstats"

if ! command -v kpackagetool6 >/dev/null 2>&1; then
  echo "Error: kpackagetool6 not found. Please install KDE Plasma 6." >&2
  exit 1
fi

if kpackagetool6 --type Plasma/Applet --show "$PLUGIN_ID" >/dev/null 2>&1; then
  echo "==> Upgrading $PLUGIN_ID..."
  kpackagetool6 --type Plasma/Applet --upgrade "$PKG_DIR"
else
  echo "==> Installing $PLUGIN_ID..."
  kpackagetool6 --type Plasma/Applet --install "$PKG_DIR"
fi

echo ""
echo "Done! To add MacStats Monitor to your top bar:"
echo "  1. Right-click your Plasma panel -> Add or Manage Widgets"
echo "  2. Search for 'MacStats Monitor' and click it"
echo "  3. Click the widget in the panel to check/uncheck any metric live"
