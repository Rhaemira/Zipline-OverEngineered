#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc \
  "$ROOT/Zipline/Models/ZipPuzzle.swift" \
  "$ROOT/Zipline/Services/ZipWorkerPool.swift" \
  "$ROOT/Zipline/Models/ZipSolver.swift" \
  "$ROOT/Shared/ZipDailyCalendar.swift" \
  "$ROOT/Shared/ZipWidgetSnapshot.swift" \
  "$ROOT/Zipline/Services/ZipDailyPuzzleFactory.swift" \
  "$ROOT/Scripts/DailyChallengeRegression.swift" \
  -o "$TMP/daily-regression"

"$TMP/daily-regression"
