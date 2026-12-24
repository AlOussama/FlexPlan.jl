# Producer reference qualification

The checkout at D:/Projekte/Code/pypsatomatpowerx was read only. Its branch was codex/paper-a-q5-memory-139 at becec6d63c0fbf2b8a160c41f87631f5270046b9. Git identified one tracked modification (src/block_gscr_converter.jl) and the untracked paths docs/data_ssot and scripts/archive.

| Input | Identity |
|---|---|
| Committed converter blob | 5aa479440b76fbb5a0e262db35602b69f24e01c0 |
| Working converter blob | 1f6d734801658f63480ce45d5c0420586ca9c573 |
| Working converter SHA-256 | aceb4661c9fe3c92e41acf44a52250af2549a46c437a162e46f319453dfa1314 |
| Project.toml SHA-256 | d48b559d813a9e987285e3ed6137ecd3443e34083204ac3bff9ae432a9089438 |
| Manifest.toml SHA-256 | 1add128f4277835349a0c13d39dc90dff82400f177e0a5c080cfe69303de5c3f |

The changed branch in the bus loop marks every declared Slack as type 3 before applying the optional AP1 expansion policy. It retains the first declaration in the legacy summary. AP1 derives exactly one declared Slack per active AC island and rewrites the type of every bus using that reference set. This rewrite leaves the AP1 snapshot bus types equal for the two source variants. With expansion policy absent, the modified source instead changes the legacy bus types for multiple declarations. The change does not modify physical branch, production-source, or shunt stamps.

The companion witness is adapted from the archived ORCH_TECH_01_20261112_01/producer/clean_ac_island_witness.jl. It loads the source files by Git blob, except the single modified source in WORKTREE mode. Each of the immutable-pin and WORKTREE runs passed 7/7 with Julia 1.11.5, --startup-file=no and --compiled-modules=existing, using the producer Project/Manifest. The synthetic case has two AC islands, a disabled branch and a lossless HVDC link. Both variants gave references A and C with AP1 enabled. With AP1 disabled the pin returned A and the modified source returned A and C. Voltage bounds and admitted HVDC boxes were checked in both runs. There were zero optimizer calls.

**Disposition** USE_PINNED_PRODUCER_BYTES_FOR_MACRO_2_1. The dirty source change is preserved. This scoped test gives no evidence of full 24-h producer-to-consumer identity or suitability of changing the legacy reference contract. Runtime provenance should identify the exact producer bytes and keep the dirty branch out of the production execution pin.
