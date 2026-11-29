#!/usr/bin/env bash
# Checks the soccer play-row logic (App/Views/PlayText.swift) against a live ESPN game, on Linux or macOS,
# without building the app: every row needs a type label, no rows left in the "Match" section, no duplicates.
# Usage: Scripts/playtext-check/run.sh [leagueKey] [eventId]   (default: soccer/eng.1 401879226, Man Utd 0–4 Brentford, 2026-11-28)
set -euo pipefail
cd "$(dirname "$0")/../../Shared"
SWIFTC="${SWIFTC:-swiftc}"
"$SWIFTC" -parse-as-library -O -o /tmp/playtext-check DiskCache.swift ESPNClient.swift GameFormatting.swift JSON.swift LeagueCatalog.swift \
  Models.swift Strings*.swift UserPrefs.swift Utilities.swift ../App/Views/PlayText.swift ../Scripts/playtext-check/main.swift
/tmp/playtext-check "${1:-soccer/eng.1}" "${2:-401879226}"
