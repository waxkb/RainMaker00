# Configuration

`RuntimeConfig`, `RobotIdentity`, `RobotFactory`, `ConfigRegistry` and `Preflight` are composition
level. They may import drive/vision/game to construct the robot; lower layers may not import them.

`framework/config` contains only the tuning gate and `LoggedTunableNumber`, which mechanisms use.
