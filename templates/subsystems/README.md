# Mechanism Java Templates

These `.template` files are proposed reusable skeletons, not classes copied unchanged from RainMaker26 and not part of a build.

## Use

1. Copy the three `StateMachineSubsystem`/`ControlState` files into the framework package.
2. Copy only the mechanism types needed (`Roller*` or `Pivot*`) and rename the mechanism/package to match the physical device.
3. Add real CTRE/REV and physics simulation implementations of the IO interface.
4. Inject all IDs, gains, gearing, setpoints, limits, and logging names from the composition root.
5. Add a game-specific coordinator above these generic mechanisms. Do not add Hub/fuel/agitation states to them.
6. Add tests for state outputs, readiness, interruption/disable stop, no-op behavior, and simulation parity before hardware use.

`PivotIONoop` sets `present=false`, so generic readiness remains false even when its zero position happens to equal the target. Real/sim IO must set `present=true`. Drive-only robots should still omit game construction entirely.

The linear actuator contract is documented in `docs/architecture/02-subsystem-and-vision-blueprints.md`; it is a new sibling template because RainMaker26 has no elevator implementation to extract.
