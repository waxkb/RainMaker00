# BLine autos

BLine is the supported path-following library. PathPlanner is not part of this template set.

## Project setup

1. Copy `templates/vendordeps/BLine-Lib.json` into the robot project's `vendordeps/` directory.
   Use the current BLine-Lib release if the project is on a newer WPILib year.
2. Copy `templates/autos/config.json` to `src/main/deploy/autos/config.json`. Replace the placeholder
   robot length/width and tune the default kinematic constraints for the physical robot.
3. Create `src/main/deploy/autos/paths/` and drop BLine GUI-exported `.json` path files there.
   The file name without `.json` is the path name.
4. Construct `BLinePathFollower` once in the composition root with the drivetrain, pose/speed
   suppliers, a robot-relative speed consumer, a pose-reset consumer, and a
   `BLinePathFollowerConfig`.
5. For simple "one path = one auto" routines, build `BLinePathChooser` and publish its chooser.
   For multi-path routines, compose commands in `game/autos` and use `AutoRegistry` metadata.

## Rules

- Path geometry lives in GUI-authored files, not Java arrays.
- Adding a path file must be the only step needed for it to appear in the simple chooser.
- Keep path names stable; they are logged and selected by name.
- Choose one transform policy: runtime alliance flip/mirror or pre-generated variants, never both.
- A missing or invalid path file must fail loudly during startup validation or command construction.
- The BLine speed consumer becomes a post-arbitration drive intent; it is not a direct device write.
- Log BLine pose/list/boolean/double callbacks under `Autos/BLine/*` through the logging adapter.
