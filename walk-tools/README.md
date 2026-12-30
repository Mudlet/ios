# The walk's tools, never merged

`App/UITests/SmallWalkUITests.swift` on this branch walks the app on an iPhone SE (3rd generation) that `ci-test.sh`
here creates, dark. It plays a game of its own on the Mac, and contacts no real one. `probe10.sh` made this branch from
`main`: `walkfolder.diff` (the engine's folder apart), `port_probe.py` (the walk's game), the walk, `ci-test.sh`'s edits.
Its paths are those of the machine it ran on. `mk_small.py` makes the walk from `EveningWalkUITests.swift`, the longer
walk of an evening's play. `get.sh <run>` fetches a run's pictures and results.

The log's lines: `WALK` what it did, `AUDIT` XCTest's findings, `OUT` what is outside the screen, `CONTRAST` its own
measure. A walk reports, and fails for little: read the log and the pictures.
