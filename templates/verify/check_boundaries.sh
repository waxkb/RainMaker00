#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

check() {
  local description="$1"
  local pattern="$2"
  local scope="$3"
  if grep -RInE "$pattern" "$root/$scope" --include='*.java.template' >/dev/null 2>&1; then
    echo "FAIL: $description"
    grep -RInE "$pattern" "$root/$scope" --include='*.java.template' || true
    fail=1
  else
    echo "ok: $description"
  fi
}

check "framework must not import game" 'import frc\.robot\.game\.' 'framework'
check "mechanism must not import game" 'import frc\.robot\.game\.' 'framework/mechanism'
check "game must not import vendor CTRE/REV" 'import com\.ctre\.|import com\.revrobotics\.' 'game'
check "mechanism base must not import game" 'import frc\.robot\.game\.' 'mechanisms'
check "game must not read DriverStation state directly" 'DriverStation\.(is|get|report)' 'game'
check "game must not read Timer directly" 'Timer\.get' 'game'
check "drive must not import PathPlanner" 'com\.pathplanner' 'drive'
check "autos must not import PathPlanner" 'com\.pathplanner' 'autos'
check "game must not import BLine" 'frc\.robot\.lib\.BLine' 'game'

exit "$fail"
