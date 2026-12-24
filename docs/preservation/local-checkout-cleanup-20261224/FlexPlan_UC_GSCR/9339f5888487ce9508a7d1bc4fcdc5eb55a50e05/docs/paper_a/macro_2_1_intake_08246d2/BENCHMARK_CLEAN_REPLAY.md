# Independent clean benchmark replay

`PASS_SCOPED_CLEAN_REPLAY` at consumer commit `4e48daa4552c1939bdb7d4f4f1b4a63c3c0a5632`. An independent reviewer exported the benchmark and its complete input closure from that commit using `git archive`, extracted the archive to an empty E: directory, and ran the exported script outside the active checkout. Julia 1.11.5 used the exported `Project.toml` and `Manifest-v1.11.toml`, with `JULIA_LOAD_PATH=@;@stdlib`, `--startup-file=no`, and `--compiled-modules=existing`. The run exited 0 after 214.6292701 seconds with zero solver calls. It used the existing package depot with the exported lock.

| Method | Synthetic thermal blocks installed | Starts by period | Objective |
|---|---:|---|---:|
| BASE | 0 | 0, 0 | 600.0 |
| G0 | 2 | 2, 0 | 1870.0 |

The analytic G0 feasible integer online counts are 2, 3 and 4. The script verifies both expected objective values and the original constraints at the analytic UC witnesses. This is a redistributable synthetic two-period planning/UC benchmark with fixed storage operation. The fixture is tracked in the BSD-3-Clause licensed consumer repository. Replay scope is BASE, direct G0, exact enumeration and primal witness verification. It supplies no production, LOCAL, G1/G2, native solver or full-size technology-variant admission evidence.

The replay and provenance files are under `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2/BENCHMARK_CLEAN_4E48DAA`.

The consumer baseline `8ce1119506c4314b5866e736871b2a52c91191ad` is an ancestor. The direct comparison to the benchmark pin reports only the new 76-line benchmark script. A live `git ls-remote` verifies the benchmark pin on `origin/codex/paper-a-q5-digest-139`.

| Artifact | SHA-256 |
|---|---|
| `source.tar` | `9bcc0d1f3a58993ee2b0cc1ec80ed7ee254d4c97784ae13e900b6252553b5dbb` |
| Exported lock | `90bb23681e138d1a178d245bd0e8fb7f457c019f7fa70e8d056047df0e5e0278` |
| BSD-3-Clause license | `ac1ff60ba1eb7d5671783fc31b8b33249af814eb6f2cddfb552c4bfcf68c88d7` |
| Synthetic MATPOWER fixture | `b7efd7234cffb84ac05e17f1f956a18f0b7e867b53036839fe3120e2f9a2fd95` |
| Benchmark Julia script | `e18865305ac889eb3ca1190605f7f7ecc55516b88ec1031eab1d5d5fcce5bad6` |
| Julia 1.11.5 executable | `93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a` |
| Raw `replay.log` | `5cc3e14d288aeafb517822c9c90b71772195ff0672544f561bfa689193ac8e70` |
| Raw `provenance.json` | `6f7e36254dba628d723d33c82944ee7dda31513659887cb7a124ad245d1e9344` |
