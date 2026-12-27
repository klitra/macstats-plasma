#!/usr/bin/env bash
set -euo pipefail

PLUGIN_ID="com.klitra.macstats"

if kpackagetool6 --type Plasma/Applet --show "$PLUGIN_ID" >/dev/null 2>&1; then
  kpackagetool6 --type Plasma/Applet --remove "$PLUGIN_ID"
  echo "Removed $PLUGIN_ID."
else
  echo "$PLUGIN_ID is not installed."
fi
