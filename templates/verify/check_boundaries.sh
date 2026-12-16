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

# Same check, but scoped to named files. Used where only the vendor adapters may
# import a vendor library and the rest of the package may not.
check_files() {
  local description="$1"
  local pattern="$2"
  shift 2
  local found=0
  for relative in "$@"; do
    if grep -InE "$pattern" "$root/$relative" >/dev/null 2>&1; then
      grep -InE "$pattern" "$root/$relative"
      found=1
    fi
  done
  if [ "$found" = 1 ]; then
    echo "FAIL: $description"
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

# "Cleanup never writes state": a finallyDo/onEnd handler may stop submitting an intent, but it may not
# install a wanted state, default goal or mechanism output. This is the rule that replaces most of an
# arbiter, so it is worth a mechanical check rather than a code-review habit.
check "cleanup must not write state" \
  '(finallyDo|onEnd|andThen|handleInterrupt)\(.*(set(State|Goal|Wanted|Position)|applySafeResponse|setVoltage|setVelocity|setPosition)' \
  'game'
check "mechanism cleanup must not write state" \
  '(finallyDo|onEnd|andThen|handleInterrupt)\(.*(set(State|Goal|Wanted|Position)|applySafeResponse|setVoltage|setVelocity|setPosition)' \
  'framework/mechanism'

# One ownership system per authority: a mechanism whose authority is a declared Resource is owned by
# the arbiter only. WPILib requirement ownership on it would be a second, stateful owner that
# disagrees with the arbiter on the cycle a command starts or is interrupted.
check "mechanism commands must not use WPILib requirement ownership" \
  'addRequirements\(|\.requires\(' \
  'framework/mechanism'

# A deadline that can change a committed decision must use the replay-aware clock; WPILib's
# withTimeout/deadlineFor/raceWith read Timer.getFPGATimestamp() and diverge in replay.
check "mechanism decision code must not use wall-clock command timeouts" \
  '(withTimeout|deadlineFor|raceWith)\(' \
  'framework/mechanism'
check "game decision code must not use wall-clock command timeouts" \
  '(withTimeout|deadlineFor|raceWith)\(' \
  'game'

# Vendor libraries stop at the IO adapters: only MotorIO* may import CTRE or REV.
check_files "mechanism kit logic must not import vendor CTRE/REV" \
  'import com\.(ctre|revrobotics)\.' \
  templates/framework/mechanism/MechanismConfig.java.template \
  templates/framework/mechanism/MotorIO.java.template \
  templates/framework/mechanism/SingleMotorMechanism.java.template \
  templates/framework/mechanism/RollerMechanism.java.template \
  templates/framework/mechanism/FlywheelMechanism.java.template \
  templates/framework/mechanism/PositionMechanism.java.template \
  templates/framework/mechanism/LinearActuatorMechanism.java.template \
  templates/framework/mechanism/MechanismCommands.java.template \
  templates/framework/mechanism/MechanismReadiness.java.template \
  templates/framework/mechanism/MechanismIntent.java.template \
  templates/framework/mechanism/MechanismRequest.java.template \
  templates/framework/mechanism/SensorIO.java.template \
  templates/framework/mechanism/DebouncedSensor.java.template \
  templates/framework/mechanism/SimMechanismPlant.java.template
check_files "physics model must not import vendor CTRE/REV" \
  'import com\.(ctre|revrobotics)\.' \
  templates/framework/mechanism/SimPhysicsModel.java.template

exit "$fail"
