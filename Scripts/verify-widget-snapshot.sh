#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc \
  "$ROOT/Shared/ZipDailyCalendar.swift" \
  "$ROOT/Shared/ZipWidgetSnapshot.swift" \
  "$ROOT/Scripts/WidgetSnapshotRegression.swift" \
  -o "$TMP/widget-snapshot-regression"

"$TMP/widget-snapshot-regression"
