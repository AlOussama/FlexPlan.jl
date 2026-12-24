# Registered D24 chronology preparation

The opt-in `scripts/paper_a/prepare_registered_d24.jl` checks the pinned canonical KW08 raw JSON SHA-256 before parsing. That exact byte pin binds the independently verified AP2 profile digest, which the helper records without recomputing the full parent projection. The historical Full37 case specification remains parent provenance. Its child marker declares the 23 February 2013 chronology, parent hours 121–144, year indices 1273–1296, q70 target, annual operation factor 365 and annual investment factor 1. The marker carries `PREPARED_CHRONOLOGY_ONLY_PRODUCTION_UNQUALIFIED`. The helper leaves each original snapshot's physical data, time weights and metadata unchanged. New child-level network indices are contiguous 1–24.

The read-only parent witness independently verified the expected raw SHA-256 `c03dfc3cd78d68e0aeb8fb6875a3875e71db5d2c2efd8d680ba1904f95a79cfe` and independently streamed the typed, sorted AP2 profile hash `13a242fc5f3e2f8f651d6d0dec2ec8d5cb8fb41e8c543b2daf03beb7879c26c2`. All 168 exact timestamps and 100 MVA bases match the pinned KW08 source. All root axis keys resolve to exactly 1–168, and original snapshot timestamps, unit dispatch and event weights, elapsed hours, and mirrored temporal rows agree. The verified calendar day maps to the exact selected row and year-index ranges.

The helper's default dry invocation accepts one explicit parent path and emits its receipt to standard output. An explicit new output directory enables the write. The resolved output parent must be on E:, existing output is refused by exclusive directory creation, and the writer checks free space before creating files. The case JSON is compact, paired with a raw-byte SHA-256, child profile hash, source provenance and writer SHA-256. No canonical or historical input is rewritten.

The independent fallback writer `registered_d24_independent_materialize.py` completed with exit 0 and wrote the case and receipt under `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2/D24_PREPARED`. It recomputed the projected hashes of the full parent and the child, and verified the child's profile again after serializing and reparsing. A separate readback verified both raw hashes, all unchanged top-level fields, all four reindexed temporal maps, all 24 original nested network objects and numeric JSON types, the temporal vector, and the marker's equality with the receipt.

The first Julia CLI probe failed at an invalid parser shorthand, which was corrected. The subsequent original helper redundantly scanned the parent profile and was interrupted without a receipt after about 14 minutes. The updated helper avoids that duplicate scan. Its redundant dry process was also interrupted after the independently prepared files became available, with exit 1 and no output or file writes. The successful materialization receipt belongs to the Python writer.

| Materialized artifact | SHA-256 |
|---|---|
| case.json (24,542,961 bytes) | `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3` |
| receipt.json | `f27666b00dcede3d56296de34677bca36c8692d604567d3b855928dc450ee3ce` |
| Child AP2 projected profile | `5cad65209bb2edae97ad786b1a595b69aa0cc07d1daea754445b5bb1cc404bcc` |
| Independent fallback writer | `131038bd6e0070db1009ee447d429c02148fa37a2610dce26af823e81d4745ee` |

The chronology receipt is input preparation evidence. Complete renewable and allocation inputs, original-model qualification, no-repeat binding, and T-FREEZE are separate dependencies.
