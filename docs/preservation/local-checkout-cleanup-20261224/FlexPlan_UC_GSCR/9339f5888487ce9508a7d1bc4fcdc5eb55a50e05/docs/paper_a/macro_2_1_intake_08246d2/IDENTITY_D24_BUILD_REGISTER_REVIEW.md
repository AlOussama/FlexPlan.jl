# D24 build-register reconciliation

Parsed the three original logs directly and compared every exported field in the nominal and sensitivity CSVs. All 18 nominal and all seven S3 rows match their raw log entries. The comparison parses the CSV's decimal comma and the JSON number into the same binary64 value. Every key is unique in its own register. All 25 entries report `JUMP_BUILT_NO_SOLVE` and use prepared D24 raw case hash `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3`.

| E: log under `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2` | SHA-256 |
| --- | --- |
| `D24_BASE_BUILD_06.log` | `101473cd763b79ab9119348fcf67dacbd714c3cf46fd9eb1359b910128c2abb0` |
| `D24_STRENGTH_BUILD_01.log` | `9a37f7b2698ee5f09d5651ddda732e4c41750b0477eb3a4360aef1e796036643` |
| `D24_SENSITIVITY_BUILD_01.log` | `2ae42afe35f9c33710931d158044f52bc69deade1f44a9629153f28becc1f3d1` |

The nominal continuous G0 builds contain 24 PSD cones at each threshold. LOCAL contains 888 PSD cones, corresponding to 37 rank-one tests per hour. The nominal mixed-integer G0 route is labeled G3 and reports 1,248 second-order cones. Mixed-integer LOCAL reports 46,176 second-order cones. These counts agree with the respective 52-edge decomposition per hour or rank-one block. Each G1/G2 build adds 888 affine lower rows relative to BASE. Mixed-integer builds contain 16,217 integer attributes. BASE has null exported alpha.

The S3 entries preserve the logged JuMP constraint types and counts and the four pinned input-file hashes of their matched nominal entries.

- **COST.** Independently reconstructed 37 ordered asset IDs and the nominal/registered binary64 installed-block tariffs from the prepared original inputs. Reimplemented the canonical digest encoding separately and reproduced the common terms digest `53696ee3ba3feb20d1f34ed299b072c3c44c8dd8411bfa9d7cd63c7b867d3899` and all three distinct position delta digests. BASE, G0 and G2 keep their respective nominal profile digests. I authored the premium helper. This hash and arithmetic check is not independent acceptance of my implementation.
- **SRC.** Only G0/G2 continuous at alpha 1 appear. The inspected source configuration retains R = 0.0015 p.u., 25 MVA block base and 100 MVA system base, with GFM X = 0.25 p.u. in place of 0.15 p.u. The independent coefficient from `(25/100) X/(R²+X²)` is 0.9999640012959534 p.u. per block, compared with nominal 1.6665000166650004. A separate variant profile digest is emitted for each target. The receipts do not contain the changed native matrix coefficients.
- **EXP.** Only G0/G2 continuous at alpha 1 appear. The inspected source keeps time-dependent dispatch limits, dispatch-to-balance and quota terms, and cost components. The 74 added projects use a full modeled connection coefficient of 1/100 p.u./MW instead of availability/100 for the exposure term. The saved inputs identify bus assignment and model capacity bounds. Independent evidence of physical connection entitlement for each nameplate is absent from these receipts.

Current reviewed source bytes were `21a8c629ae41eb1463f98d6eaa81feaf8c693617f82f6be20b3950073ea65681` for the probe, `bebe7b06007dee284144f95a4fe143c5b90d2ddd612f072365d2e572d08ce953` for the builder, `f8fe35e28ec4b016db78d2cc199738ce90bc19838f7ce1839ceeff22d8fe36d5` for expansion and `f4a82e7afec35d4a03eb3745d513539d0712b45c8593435fffb24c7923267cc2` for the premium helper. The logs bind the input hashes and variant profiles but do not themselves bind these complete source bytes to their launches. This is build-register evidence. It provides no native coefficient parity for unchanged rows, objective readback from the solver backend, route qualification or T-FREEZE disposition. No model or optimizer was run for this check.
