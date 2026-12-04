# Template verification

These scripts are deliberately dependency-free. They complement, but do not replace, compiling the
templates in a real WPILib/AdvantageKit project with the annotation processor.

Boundary checks include the BLine-only path policy: drive/autos may not import PathPlanner, and
game code may not import BLine.

```bash
./verify/check_boundaries.sh
./verify/sync_templates.sh /path/to/robot/src/main/java
```

`sync_templates.sh` copies every `.java.template` into the target tree after stripping the suffix.
It refuses to overwrite an existing `.java` file unless `--force` is passed. Then run
`./gradlew compileJava test` in the robot project. The annotation processor must generate
`*AutoLogged` classes; a missing generated class means the template was copied without the
AdvantageKit processor configured.
