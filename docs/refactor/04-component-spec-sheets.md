# 04 — Component Spec Sheets

## 1. How to read these sheets

- **Tier:** P = permanent foundation, S = semi-permanent shape, V = volatile game logic, M = mixed and must be split.
- **Keep:** the responsibility/contract worth carrying forward.
- **Annual inputs:** values expected to change by robot or season.
- **Gate:** minimum verification before reuse.
- Paths are relative to `RainMaker26/src/main/java/frc/robot/` unless noted.

These sheets describe the analyzed implementation and its recommended extraction. Proposed APIs are design targets. All components also inherit the normative [runtime/arbitration/safety](../architecture/04-deterministic-runtime-arbitration-and-safety.md), [performance](../architecture/05-performance-controls-and-autonomy.md), and [verification/release](../architecture/06-verification-replay-and-release.md) contracts.

## 2. Runtime, composition, and framework components

### 2.1 Robot lifecycle — `Robot.java`

| Field | Specification |
| --- | --- |
| Tier | M → P after extraction |
| Keep | `LoggedRobot`; build/Git metadata; real/sim/replay receiver setup; WPILOG/NT4; PDH logging; `Logger.start()` ordering; pre/scheduler/post timing; auto scheduling/cancel; test cancellation |
| Inputs | Robot mode, runtime config, USB writability, `BuildConstants`, selected auto |
| Outputs | WPILOG/NT4, scheduler execution, enable/disable/test lifecycle calls |
| Annual inputs | Log locations, PDH ID/type, brownout policy, webserver setting, dependency APIs |
| Remove/relocate | `Constants.AUTO_WINNER`, game-message parsing, `AutoWinner` SmartDashboard output |
| Gate | Real log creation/fallback, sim startup, replay source/output, no game imports, all mode transitions safe |

### 2.2 Composition root — `RobotContainer.java`

| Field | Specification |
| --- | --- |
| Tier | M; target is small composition-only class |
| Keep | Robot-type IO selection; all subsystems constructed; no-op missing hardware; vision consumer wiring; default drive; disabled pose preview; NT flush; path warmup |
| Current additional responsibilities | Shot calculators/config maps, `SuperStructure`, PathPlanner game commands, OI, auto shooting sequence, hopper launch tracking, systems test, vision lifecycle |
| Target collaborators | `RobotFactory`, `DriveServices`, `Vision`, `GameCoordinator`, `GameOI`, `AutoRegistry` |
| Annual inputs | Robot identity and configuration-selected factories |
| Gate | Class contains construction/delegation only; no game constants/state enums/button logic; drive-only config needs no dummy shooter objects |

### 2.3 Global configuration — `Constants.java`

| Field | Specification |
| --- | --- |
| Tier | M |
| Keep | Concept of explicit robot identities and small runtime logging/power config |
| Current contents | 2026 field layout and auto winner, robot serials, CAN IDs/buses, drivetrain maximums, PathPlanner geometry, shot interpolation maps/ranges, camera names, Quest transform, controller port |
| Extraction | `RuntimeConfig`, per-robot `HardwareConfig`, generated drive config, `VisionConfig`, and `game/GameConfig` |
| Gate | No static mutable game state; no shot maps below game; one source for each value; unknown hardware behavior is explicit |

### 2.4 Generic state lifecycle — `StateMachineSubsystem.java`, `StateMachineSubsystemIO.java`, `ControlState.java`

| Field | Specification |
| --- | --- |
| Tier | P/S |
| Keep | Generic `I extends LoggableInputs`, injected IO and input processing where that abstraction genuinely fits |
| Current use | Only `Indexer`; other mechanisms duplicate lifecycle manually |
| Change | Split acquisition/decision/control/output phases; add timestamp/validity, resource ownership and configured safe responses; do not force unique mechanisms into a base class |
| Gate | Fake IO proves phase order and independent ownership; stale release cannot write; disable applies the configured response; logging has no side effects |

### 2.5 Command instrumentation — `utils/CommandLogger.java`

| Field | Specification |
| --- | --- |
| Tier | P |
| Input | Command and unique name |
| Output | `Commands/<name>/Running` false at wrapper creation, true before start, false in `finallyDo` |
| Keep | Non-invasive command decorator and finally-based cleanup |
| Limitation | Only wrapped commands are covered; no interruption reason or scheduler-wide lifecycle |
| Gate | Normal finish and interruption both clear running state; names unique; consider scheduler-wide initialize/finish/interrupt hooks |

### 2.6 Robot environment input — proposed

| Field | Specification |
| --- | --- |
| Tier | P contract; V interpretation |
| Inputs | Enabled/auto/teleop/DS attached, alliance, game message, match time, replay timestamp |
| Consumers | Auto chooser, alliance transforms, game rules; no direct DS reads in game transitions |
| Gate | Same logged environment yields same game transitions during replay; missing DS/message defaults tested |

### 2.7 Deterministic runtime and snapshot — proposed

> Historical proposal. The adopted target is the four-stage cycle (`Acquire`, `Decide`, `Constrain`,
> `Commit`) with narrow frozen cycle inputs; see `../architecture/04-…§3-4` and
> [the deferred-design note](06-deferred-designs.md#1-nine-phase-runtime-and-a-whole-robot-snapshot-record).
> The "Keep" row below is superseded on **immutable per-cycle snapshot** and on the epoch/lease
> machinery.

| Field | Specification |
| --- | --- |
| Tier | P |
| Keep | Explicit phase execution, immutable per-cycle snapshot, timestamp/validity envelopes, bounded queues, decision provenance and per-stage timing |
| Inputs | Raw AutoLogged IO/environment/OI, ordered asynchronous observations, replay clock, validated config |
| Outputs | RobotSnapshot, SafetyState, GrantedIntentFrame, committed requests and complete trace |
| Annual inputs | Freshness limits, resource declarations, loop/queue budgets and physical configuration |
| Gate | Same-cycle consistency, no direct output bypass, deterministic queue ordering, bounded blocking, target-hardware timing and exact replay decisions |

### 2.8 Intent arbiter — proposed

> Historical proposal. The adopted target is WPILib requirements + declared resources + a published
> priority table, with no registry, leases, epochs or preemption protocol; see
> [the deferred-design note](06-deferred-designs.md#2-arbiter-with-registry-assigned-request-ids-incumbency-tie-break-composite-transfer).

| Field | Specification |
| --- | --- |
| Tier | P mechanism; V resource/priority policy |
| Keep | Atomic resource sets, priorities, renewable leases, epochs, preemption/suspension, fallback and idempotent token-checked release |
| Inputs | All candidates for a cycle, mode policy, existing leases |
| Outputs | One immutable grant frame and grant/deny/preempt/expire/stale-release trace |
| Gate | Candidate permutation independence, equal-priority policy, composite atomicity, stale-release protection, disable epoch invalidation and recovery/OI/auto conflict scenarios |

### 2.9 Safety, fault, and capability manager — proposed

| Field | Specification |
| --- | --- |
| Tier | P contracts; S physical policy; V legal degraded tasks |
| Keep | Independent post-arbitration authority, request validation, collision/power constraints, fault latching/reset and capability degradation |
| Inputs | Snapshot, granted/proposed requests, geometry, electrical/thermal state, fault policy |
| Outputs | Modified/rejected requests, safe responses, capabilities and limiting-reason trace |
| Gate | Malicious/invalid intents cannot bypass safety; stale feedback response; collision/power feasibility; fault detection/latch/reset/recovery and degraded-operation matrix |

## 3. Swerve and autonomous infrastructure

### 3.1 Swerve subsystem — `subsystems/CommandSwerveDrivetrain.java`

| Field | Specification |
| --- | --- |
| Tier | M → P/S after extraction |
| Keep | CTRE swerve subsystem registration; cached state; field-centric drive; facing-angle control; x-out; heading lock/snap; auto rotation override; pose/speed/commanded-speed APIs; vision sink; SysId; simulation notifier; Field2d/module/gyro logs |
| Inputs | Tuner drivetrain/module constants, drive config, driver axes, target headings, robot/path configs, vision measurements |
| Outputs | CTRE swerve requests, pose/speeds, alignment status, path/heading telemetry |
| Annual inputs | Maximum translation/angular speed, deadbands/response, heading gains/tolerances, BLine gains, drive request type |
| Coupling to remove | Global `Constants.getMaxSpeed/getRobotType`; WoodBot-specific superclass import; duplicated path config selection; path library kept behind an adapter |
| Gate | Multiple generated configs instantiate the same base; blue/red driving, heading alignment, auto rotation cleanup, vision timestamp conversion, sim determinism, SysId selection |

**Specific superclass issue:** the class extends `WoodBotDrivetrain.TunerSwerveDrivetrain`, although comp/practice/2025 generated classes each define an equivalent nested class. Introduce a shared `PhoenixSwerveDrivetrain extends SwerveDrivetrain<TalonFX,TalonFX,CANcoder>` or extend the CTRE generic directly; generated factories should only supply constants. This is required before the class is robot-neutral.

### 3.2 Generated drivetrain definitions — `generated/*.java`

| Field | Specification |
| --- | --- |
| Tier | S configuration, not P values |
| Keep | Tuner X schema and factory shape; gear ratios, coupling, wheel radius, gains, motor arrangement, feedback source, current/slip limits, CAN/gyro/module data, sim inertia/friction |
| Current variants | `CompBotDrivetrain`, `PracticeBotDrivetrain`, `WoodBotDrivetrain`, `Drivebase2025` |
| Stale asset | `TunerConstants.java` has no references outside itself in analyzed source; remove or explicitly designate rather than keeping a fifth divergent config |
| Annual inputs | Regenerate and validate every physical value; retain versioned Tuner project/export |
| Gate | Module order/signs and encoder offsets checked; max speed matches runtime/path config; CAN IDs unique; real drive and auto characterization |

### 3.3 PathPlanner adapter — inside `CommandSwerveDrivetrain`

| Field | Specification |
| --- | --- |
| Tier | P integration/S gains and config |
| Inputs | Pose/reset/speeds, `RobotConfig`, PID constants, alliance flip policy, robot-relative speeds and feedforwards |
| Outputs | Discretized `ApplyRobotSpeeds`, path logs, named path commands |
| Keep | AutoBuilder callback mapping, wheel force feedforwards, 20 ms discretization, warmup, current/target/active path logs |
| Change | Constructor injection of `BLinePathFollowerConfig`; validate against Tuner; explicit flip policy; scoped global rotation override; final output becomes a post-arbitration control reference rather than a direct drive write |
| Gate | Both alliances, arbitration handoff, path following with/without heading override, disable/interrupt cleanup, missing GUI config alert |
| Target disposition | PathPlanner is removed; use the BLine adapter in §3.4 |

### 3.4 BLine adapter — `createBLinePathBuilder()` and logging

| Field | Specification |
| --- | --- |
| Tier | S required adapter |
| Inputs | Path constraints/waypoints, pose/speeds, translation/rotation/cross-track PID, pose reset |
| Outputs | Robot-relative speeds and `Autos/BLine/` logs |
| Change | Isolate behind a path-follower interface; BLine is the target path library |
| Gate | Path reset/follow behavior and logging parity with the BLine test route |

### 3.5 Path preload — `utils/PathProvider.java`

| Field | Specification |
| --- | --- |
| Tier | S, provisional |
| Keep | Startup parsing intent and fallback error reporting |
| Observed limitation | `initialize()` populates a private map; `fromPathFile()` has no call sites, so PathPlanner is not shown consuming that cache |
| Decision | Integrate through a supported loader and measure, or remove in favor of warmup/supported preloading. The target validates BLine deploy paths at startup instead. |
| Gate | Instrumented test demonstrates no repeated disk read/JIT stall on first auto path |

### 3.6 Auto selection — `AutoChooser.java`, `autos/NamedAutoWithPose.java`

| Field | Specification |
| --- | --- |
| Tier | M |
| Keep | Named auto + start pose record; BLine registry; sorted options; alliance updates while disabled; selected start-pose reset; none option |
| Volatile | `AutoZone` trench/bump/hub taxonomy, field boundaries, Drivebase prefix bypass, game auto constructors |
| Change | Register `AutoRoutine` metadata; inject game filters/factories; avoid name-prefix semantics |
| Gate | Existing chooser unit-test equivalents, missing selection/paths, red/blue filtering, pose reset only before first auto |

### 3.7 Season auto compositions — `autos/BLineAutos.java`, `DrivebaseAutos.java`, `BLinePaths.java`

| Field | Specification |
| --- | --- |
| Tier | V |
| Keep as examples | Shared scoring supplier, path+intake deadline composition, start pose from first waypoint, missing-path fallback, drive-only routines |
| Replace | All path names, field coordinates, routines, shot sequences, robot-specific special cases |
| Gate | Finite commands, initialized completion trackers, all alliances/zones, cleanup and simulation/full-field tests |

## 4. Mechanism component sheets

### 4.1 Intake roller — `Intake/IntakeRoller/`

| Field | Specification |
| --- | --- |
| Tier | M → S generic roller + V intake/jam policy |
| Hardware | CB/PB: two SparkFlex with leader/opposed follower and independent encoders; WB: one SparkFlex; `FlywheelSim`-style REV sim; no-op |
| Inputs | Position/RPM/voltage/current arrays, digital sensor flag, supply current scalar |
| Outputs | Duty cycle, velocity RPM, stop, runtime PID updates |
| Current states | `IDLE`, `INTAKING`, `ASSIST_SHOOTING`, `REVERSING`, `JAM_DETECTED`, `UNJAMMING` |
| Keep | Closed/open-loop abstraction, dual motor telemetry, stall current+low RPM jam concept, bounded unjam attempts, direct test commands |
| Change | Inject forward/reverse strategy instead of WoodBot branch; move assist-shooting and retry policy up; cache jam result; add connected health |
| Gate | Per-motor direction/health, jam timing/recovery/retry tests, sim disturbance, stop cleanup |

### 4.2 Intake pivot — `Intake/IntakePivot/`

| Field | Specification |
| --- | --- |
| Tier | M → S pivot + V agitation |
| Hardware | CB/PB TalonFX, sensor-to-mechanism ratio, Motion Magic/position requests, current limits, brake, soft limits; `SingleJointedArmSim`; no-op |
| Inputs | Position degrees, velocity degrees/s, voltage/current, brake mode, connected |
| Outputs | Normal/smooth/aggressive position degrees, duty cycle, zero, brake/coast |
| Current behavior | Stow/deploy, low/high/progressive agitation, soft-limit profile selection, stall backoff |
| Keep | Position readiness, profiles, limits, connectivity alert, physics/visualizer |
| Change | Generic pivot target API; move agitation/progressive/stall-backoff policy to game; validate gear ratio TODO and zero strategy |
| Gate | Travel/soft limits, gravity/inversion, target tolerance, stall detection, zeroing, real/sim config parity |

### 4.3 Indexer — `Indexer/`

| Field | Specification |
| --- | --- |
| Tier | S |
| Hardware | CB/PB/WB SparkMax + relative encoder and velocity PID/FF; REV sim; no-op |
| Inputs | Position, RPM, voltage, stator/supply current, optional capacity/proximity fields |
| Outputs | Duty cycle, velocity RPM |
| Current states | `OFF`, `ASSIST_INTAKING`, `INDEXING`, `REVERSING`; wanted and internal states mirror |
| Keep | Best current user of generic `StateMachineSubsystem`; simple testable state→output mapping |
| Change | Generalize names/states to roller; add connection health; decide whether unused sensor fields belong here |
| Gate | Existing state tests retained; RPM units, follower/encoder direction, stop behavior |

### 4.4 Hopper roller — `HopperRoller/`

| Field | Specification |
| --- | --- |
| Tier | M → S roller + V hopper policy |
| Hardware | CB/PB SparkFlex velocity/duty control; sim/no-op |
| Inputs | Position, RPM, voltage, stator/supply current |
| Outputs | Duty cycle and RPM |
| Current states | `OFF`, `ROLLING`, `UNJAMMING`, `PREVENT_JAM`, `REVERSING` |
| Keep | Simple state wrapper and direct run/stop command |
| Change | Move prevent-jam/unjam meanings to game config; add connectivity and correct any estimated supply-current semantics |
| Gate | State setpoint tests, brake/coast and inversion validation, disable stop |

### 4.5 Hopper sensor — `HopperSensor/`

| Field | Specification |
| --- | --- |
| Tier | M → S sensor + V latch/fail-safe policy |
| Hardware | CTRE CANrange with proximity threshold/hysteresis/FOV/short-range mode; sim; no-op |
| Inputs | Activated, distance meters, connected |
| Processing | 100 ms both-edge debounce; live tracking versus agitation latch; disconnected resolves `FULL` |
| Keep | CANrange config adapter, debounced sensor pattern, explicit fail-safe concept |
| Change | Represent `UNKNOWN`/presence explicitly; move agitation latch and `FULL/HALF_EMPTY` game semantics up; configure no-op value |
| Gate | Debounce/latch/falling-edge tests, disconnect and no-op tests, FOV/threshold hardware validation |

### 4.6 Flywheel — `Shooter/Flywheel/`

| Field | Specification |
| --- | --- |
| Tier | S with some V launch policy |
| Hardware | CB/PB/WB dual TalonFX; bang-bang duty spinup, bounded torque-current hold, voltage PID coast, leader/opposed follower; traditional PID variants; CTRE physics sim; no-op |
| Inputs | Per-motor position/RPM/voltage/stator/supply/connected |
| Outputs | Spinup/hold/coast RPM and duty cycle |
| Current states | `OFF`, `SPINNING_UP`, `AT_SETPOINT`, `RECOVERING`, `UNDER_SHOOTING`, `COAST`; launch count inferred from debounced RPM dip |
| Keep | Separate control modes, high-rate signal handling, per-motor health, readiness/recovery/disturbance model |
| Change | Inject coast strategy instead of robot-type branch; make launch detector optional/sensor-based; align sim controller semantics or document limitations |
| Gate | State-transition tests including sustained underspeed, launch count, follower health, real/sim RPM units, disable/interruption |

### 4.7 Flywheel kicker — `Shooter/FlywheelKicker/`

| Field | Specification |
| --- | --- |
| Tier | S/V |
| Hardware | CB/PB SparkFlex, WB SparkMax; spinup/hold control slots; sim/no-op |
| Inputs | Position/RPM/voltage/current plus currently stubbed sensor fields |
| Outputs | Duty, generic RPM, spinup RPM, hold RPM |
| Current states | Idle/kicking/reversing with spinup/at-setpoint/recovering/under-kicking; kick count |
| Keep | Feeder velocity wrapper and recovery detection if useful in a future shooter |
| Change | Generic feeder naming; add connection inputs; implement or remove unavailable sensor fields; complete sim velocity-control TODO |
| Gate | Ready/recovery/reverse tests, sensor validity, sim parity, stop behavior |

### 4.8 Hood — `Shooter/Hood/`

| Field | Specification |
| --- | --- |
| Tier | M → S pivot + V hood policy |
| Hardware | CB/PB TalonFX Motion Magic/position, soft/current limits, brake; WB SparkMax; arm sim/no-op |
| Inputs | Position degrees/rotations, velocity, voltage/current, connected |
| Outputs | Smooth/aggressive position degrees, duty cycle, zero |
| Current behavior | Idle/aiming/ducked, target supplier, readiness, hood-up alert, hard-stop zero command |
| Keep | Pivot position control and explicit zeroing composition shape |
| Change | Remove duck-zone supplier/hood-up game alert; generic pivot config; avoid unconditional zero-on-construction unless mechanically validated |
| Gate | Soft limits, zero timeout/cleanup, real/sim limits and gains, readiness used by scoring |

## 5. Vision component sheets

### 5.1 Vendor-neutral contract — `Vision/VisionIO.java`, `VisionMeasurement.java`

| Field | Specification |
| --- | --- |
| Tier | P/S |
| Inputs per source | Connected, pose observations, tag IDs, target tx/ty/pipeline/tag, camera pose, battery/latency, optional IMU data |
| Observation | FPGA timestamp, Pose3d, ambiguity, tag count, closest tag distance, source type |
| Accepted measurement | FPGA timestamp, Pose2d, x/y/theta std-dev matrix |
| Controls | LED, pipeline, snapshot, IMU seeding/assist, throttle, pose seed |
| Change | Explicit source name/config, timestamp units, optional health fields; avoid bloating common inputs with every vendor feature if interfaces can compose |
| Gate | AutoLog round trip, no observations/empty arrays, timestamp and matrix correctness |

### 5.2 Fusion/filter service — `Vision/Vision.java`

| Field | Specification |
| --- | --- |
| Tier | M → S |
| Keep | Ordered source maps, one AutoLogged input per source, disconnect alerts, per-source accepted/rejected counts, cumulative rejection stats, field bounds, type-specific trust |
| Current filters | Disconnected, no camera tags, single-tag ambiguity >0.3, |Z| >0.75 m, field bounds; Quest bypasses tag checks |
| Current trust | Tag distance interpolation (0.25 m near to 3.0 m far x/y; theta effectively ignored); Quest 0.02 m and 5° |
| Change | Inject field/filter/trust config; log accepted poses/std-devs and rejection reasons; duplicate-source detection; use deterministic acquisition-stage immutable batches with sequence/overflow policy; add innovation/integrity monitoring |
| Gate | Filter/calibrated-trust/timestamp/replay tests, multi-source sim, camera/Quest loss and stable bounded recovery |

### 5.3 Limelight — `VisionIOLimelightBase.java`, `VisionIOLimelight3G.java`, `VisionIOLimelight4.java`

| Field | Specification |
| --- | --- |
| Tier | S |
| Keep | Shared NT reads, heartbeat, robot orientation/rate suppliers, MegaTag2 only, raw fiducials/tag validation, camera pose, LED/pipeline/snapshot; LL4 IMU/throttle extensions |
| Current prefilter | No result/target, gyro rate >720°/s, non-MT2/no tags, pose heading mismatch >120° |
| Annual inputs | NT names, camera calibration/pipeline, filters, throttle, IMU assist alpha/modes |
| Change | Inject `FieldConstants.FIELD_LAYOUT` and `Constants` throttle; call intended LL4 IMU assist on enable; log result age/rejection causes |
| Gate | Orientation/flush ordering, LL3G/LL4 hardware, seed→assist→seed lifecycle, no stale/no-tag observations |

### 5.4 PhotonVision simulation — `VisionIOPhotonSim.java`, `VisionSimConstants.java`

| Field | Specification |
| --- | --- |
| Tier | S |
| Keep | `VisionSystemSim`, AprilTag layout, camera sim calibration/FPS/latency/range, multi-tag then lowest-ambiguity estimate, true pose supplier, debug Field2d |
| Annual inputs | Real camera name/transform/calibration/noise/latency/sight range |
| Change | Replace placeholder camera name/transform; remove or use currently unused single/multi-tag std-dev constants; consider all unread results; validate closest-distance semantics |
| Gate | Known-pose tag tests, no-target behavior, estimated timestamp/IDs, real/sim observation parity when real adapter is added |

### 5.5 QuestNav — `VisionIOQuestNav.java`

| Field | Specification |
| --- | --- |
| Tier | S |
| Keep | `commandPeriodic`, all unread pose frames, connected/tracking filtering, robot↔Quest transforms, fixed latency offset, tracking/battery alerts, pose seeding |
| Inputs | Quest pose frames, tracking/connection, battery/latency, robot-to-Quest transform |
| Outputs | Quest-type observations with zero tags and independent trust |
| Annual inputs | Measured mount transform, measured latency, trust, low battery threshold, reacquisition policy |
| Gate | Transform round trip, stale/invalid/non-tracking frames, disconnect/reacquire/pose jump, measured latency and hardware seed |

## 6. Targeting, field, and game-policy components

### 6.1 Moving-target calculator — `Shooter/ShotCalculator.java`

| Field | Specification |
| --- | --- |
| Tier | S when shooting shape applies; otherwise omit |
| Inputs | Name, pose/target/velocity suppliers, hood/flywheel/TOF interpolation maps, robot-to-shooter transform, distance limits, max speed, speed compensation percent |
| Outputs | Target heading, hood degrees, flywheel RPM, time of flight, validity; cached once until cleared |
| Keep | Shooter offset, robot-relative→field velocity, rotational contribution, iterative TOF convergence, clamped map lookup versus unclamped validity, rich logs |
| Change | Remove `FieldConstants.Hub.topCenterPoint` log; make iteration count/tolerance configurable and convergence-tested; verify shooter-offset Y TODO; rename generic `logHubPosition` |
| Gate | Existing cache/convergence tests plus offset rotation, moving toward/away, range boundaries, zero max speed, map bounds, invalid/non-finite inputs |

### 6.2 Alliance transforms — `utils/AllianceFlipUtil.java`

| Field | Specification |
| --- | --- |
| Tier | M → S |
| Keep | Blue-origin 180° transforms for translation/pose/rotation, including 3D |
| Change | Inject field dimensions and alliance snapshot; current static calls read `FieldConstants` and DS directly |
| Gate | Round-trip and blue/red identity/transform tests; missing alliance policy |

### 6.3 Field geometry — `utils/FieldConstants.java`

| Field | Specification |
| --- | --- |
| Tier | V, with a reusable field-layout loader shape |
| Contents | 2026 official/welded layout and Hub/Bump/Trench/Tower dimensions/zones/pass points |
| Change | Move to game season package; inject only layout/dimensions into vision/alliance utilities; remove duplicate unused `Constants.FIELD_LAYOUT` |
| Gate | Tag IDs/poses and dimensions against official layout, blue-origin convention, no `.get()` on missing tag without validation |

### 6.4 Field-zone rules — `utils/PositionUtils.java`

| Field | Specification |
| --- | --- |
| Tier | V |
| Current responsibilities | Duck/trench detection with shooter offset, alliance/opposite zone, passing/no-fly zones, nearest passing target, logging |
| Keep as test example | Pure geometry with extensive boundary tests |
| Change | Accept alliance as input instead of direct DS/static flip; move to game field service |
| Gate | Existing boundary/rotation/nearest-target tests ported to the new game |

### 6.5 Match rules — game parts of `RobotUtils.java`, `HubShiftTracker.java`

| Field | Specification |
| --- | --- |
| Tier | V (`isUsbWriteable` is P and must be separated) |
| Current responsibilities | USB detection; auto-winner message parsing; auto checkpoints; hub active at shot landing; shift grace periods; phase/time-left dashboard |
| Change | Split USB utility into runtime logging; create pure `GameRules`/`MatchPhaseTracker` consuming environment inputs; remove `Constants.AUTO_WINNER` duplication |
| Gate | Existing game-time/auto-winner tests, shot landing across boundaries, missing alliance/message, replay |

### 6.6 Game coordinator and nested states — `SuperStructure`, `IntakeStateMachine`, `ShooterStateMachine`, `TargetSelectionStateMachine`

| Field | Specification |
| --- | --- |
| Tier | V |
| Keep as patterns | Coordinator owns child wanted states; nested update/apply/log; separate target selection/readiness; individual readiness logs; default/idle/unjam states |
| Replace | Hub/outpost/auto-cycle/forced shots, trench/pass zones, fuel agitation, pre-shot unjam, match-dependent firing, concrete constructor graph |
| Change | Consume small service interfaces/snapshot; produce resource-scoped candidates; use lease/epoch arbitration; move pure transitions into unit-tested policies |
| Gate | Existing shooter/target tests plus complete transition/conflict table, atomic resources, preemption/stale release, bounded recovery, disconnected sensors, safety interaction and replay |

## 7. Support and verification assets

| Component | Tier | Reuse specification |
| --- | --- | --- |
| `utils/LimelightHelpers.java` | S vendor utility | Treat as vendor-generated code; update deliberately and avoid local game edits |
| `commands/*TuneCommand.java` | S test tooling | Keep out of competition OI; log tunables and require/stop the mechanism |
| `commands/XOutWhileAligningCommand.java` | S drive assist | Keep generic heading suppliers; inject alliance/drive policy; test FACING_ANGLE↔X_OUT transitions |
| `test/AutomatedTestRobot.java` | P test harness | Keep smoke shape; add physical outcomes, fault injection, performance/resource assertions and scenario provenance |
| `src/test/java` | Mixed | 107 passing tests at baseline; add property/model-based arbitration, safety, estimator and bounded-recovery tests with their owning tier |
| `.github/workflows` | P | Build, unit/property test, format/static analysis, simulation assertions, full decision-replay corpus, package dependencies and algorithmic performance regression |
| `src/main/deploy/elastic-layout.json` | M | Split generic drive/health/auto layout from REBUILT hub/match-phase widgets |
| `scripts/*auto*.py`, deploy path assets | V | Regenerate per game; test transforms and audit missing/orphan paths in CI |

## 8. Minimum new-component spec template

Copy this sheet whenever adding a mechanism or service:

```text
Name / package:
Tier (P/S/V):
Responsibility (one sentence):
Owner (who writes outputs/wanted state):
Constructor dependencies:
Configuration (IDs, geometry, gains, limits, setpoints):
AutoLogged inputs (names + units + connection/validity):
Outputs (vendor-neutral methods + units):
Wanted states / internal states:
Observation timestamps/validity and consumer freshness limits:
Readiness accuracy/latency/prediction and failure behavior:
Intent resources, priority, lease, preemption and stale-release behavior:
Independent interlocks, degraded capabilities and safe responses:
Commands (requirements, measured finish, timeout, interruption, token cleanup):
Disable/enable behavior:
Execution/allocation budget and physical performance gates:
Simulation model and injectable faults:
Log keys, decision trace and dashboard widgets:
Unit/property/simulation/replay/fault/hardware tests:
Reuse evidence or reason for a custom mechanism:
Game dependencies (must be none for P/S):
```
