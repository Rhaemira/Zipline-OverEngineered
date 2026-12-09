#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc \
  "$ROOT/Zipline/Models/ZipPuzzle.swift" \
  "$ROOT/Zipline/Services/ZipWorkerPool.swift" \
  "$ROOT/Zipline/Models/ZipSolver.swift" \
  "$ROOT/Scripts/SolverRegression.swift" \
  -o "$TMP/solver-regression"

"$TMP/solver-regression"
