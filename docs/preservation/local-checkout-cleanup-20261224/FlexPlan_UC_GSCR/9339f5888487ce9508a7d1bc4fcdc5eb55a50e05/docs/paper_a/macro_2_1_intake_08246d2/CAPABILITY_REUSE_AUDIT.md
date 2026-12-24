# Macro 2.1 capability reuse audit

Static inspection of the FlexPlan intake baseline 8ce1119506c4314b5866e736871b2a52c91191ad. IC dispositions below cover the scope in assignment 33 at 08246d200da195f04e0bf07805f7296d54fbf426. This is an intake receipt. Integrated acceptance and T-FREEZE require independent native, actual-case, and replay evidence.

| IC | Static disposition | Source evidence and remaining qualification |
|---|---|---|
| 01 | REUSE_NEEDS_QUALIFICATION | Full37 historical manifest and digest guards in src/core/paper_a_full37.jl. Producer delta, case lineage, rights, and registered short admission need verification. |
| 02 | EXTEND_REQUIRED | src/core/paper_a_formulations.jl allows finite nonnegative thresholds. Historical Full37 admits 0.5, 1, 2. Preserve it and admit alpha 3 on the separately versioned registered route. BASE has no strength rows. |
| 03 | REUSE_NEEDS_QUALIFICATION | src/core/paper_a_regional.jl and paper_a_diagnostics.jl expose ordered passive/affine matrices and eigenvalue/Schur checks. Independent stamp, base, plane and original-state comparison required. |
| 04 | EXTEND_REQUIRED | Full37 and run_week_strength_comparison.jl pin the historical horizon and associated checks. Parameterize the registered 24 h path and verify initial/cyclic semantics and weights. |
| 05 | REUSE_NEEDS_QUALIFICATION | finalize_paper_a_strength! attaches additional exposure once in original coordinates. Verify actual coefficient inputs and one-factor source, exposure and premium variants before admission. |
| 06 | CONDITIONAL_ROUTE | No active Rayleigh separator found in src or scripts/paper_a. Assignment 33 permits the existing exact G3 route when its domains, supported backend and no-repeat condition are established. |
| 07 | REUSE_NEEDS_QUALIFICATION | G0/G1/G2/G3 and original-domain native readback exist. Registered 24 h DCP integrated builds and integer compatibility require qualification. |
| 08 | LEGACY_DIAGNOSTICS_ONLY | Preserve existing diagnostic M paths and original domains. New M optimization excluded by assignment 33. |
| 09 | HISTORICAL_ONLY | R3 P/Q references and original qualification are reuse-only. No new P/Q variants. |
| 10 | OUT_OF_SCOPE | New AC recovery excluded by assignment 33. |
| 11 | REUSE_NEEDS_QUALIFICATION | Existing Full37 grouped UC/storage and carrier tests. Verify actual 24 h initial/minimum-down windows, cyclic energy, cost and time weights. |
| 12 | EXTEND_REQUIRED | Existing AP3 pipeline and weekly runner are useful primitives. Weekly runner relies on 168 h assertions and source-text substitutions. Add the registered configuration/admission path using existing builders. |
| 13 | REUSE_NEEDS_QUALIFICATION | NativeG3Solver, G3EquivalentConditioning and WeekStrengthAdmission cover native attributes, transformations, readback and numerical controls. Bind map, settings and caps to actual variants. |
| 14 | REUSE_NEEDS_QUALIFICATION | Existing original audit and R3 readback/qualification preserve numerical point ceilings versus exact certificates. New DCP targets require independent original coordinate checks. |
| 15 | EXTEND_REQUIRED | Existing weekly and AP3 exports contain replay coordinates and diagnostics. Map historical artifacts and populate missing required tables in the accepted schema. |
| 16 | REUSE_NEEDS_QUALIFICATION | test/paper_a_fixtures.jl and test/paper_a_ap3.jl are public synthetic fixture candidates. Need one redistributable chronological planning/UC benchmark covering registered method guarantees and independent clean replay. |
| 17 | PENDING | Freeze actual case, runtime, settings, native models and independent receipts only after variant qualification. |
| 18 | IMPLEMENT_REQUIRED | LOCAL currently appears in postprocessing only. Attach every original rank-one block after additional exposure is finalized. Preserve zero-exposure blocks, use PSD on the direct continuous route or full edge decomposition on qualified symmetric-Z input, and independently verify original blocks. |

## Exact integer route and receipt scope

- src/core/paper_a_formulations.jl implements the exact standard SOC edge lift with finite symmetric nonpositive offdiagonals and residual node rows. The weekly DCP runner already retains integer domains and attaches Gurobi for G3 MISOCP. Its optional equivalent coordinate copy protects discrete variables. Preserve original variable mapping, pass native coefficient/domain readback, and carry numerical point versus proof distinctions through all exports.
- The G3 route represents G0 only on its stated original matrix domain. Reuse of its previously executed attempts is subject to no-repeat equivalence. An unavailable archive does not permit a repeat. Full37 alpha 1/2/3 and LOCAL are not qualified by the historical runner's G3 syntax alone.
- docs/paper_a/direct_gscr_r3/06_qa/REGRESSION_RESULTS.json reports 625 passing Julia checks. The independent final review reports nine no-solve historical native P/Q reference builds, three replay-integrity test groups and one exact native positive fixture with ten mutation controls. DCP native coverage is scoped to small attachment/regression fixtures. Historical native G0 identity remains unverified, LPAC G3 is sensitivity-only, and transferred G3 lower certificates retain projection-equivalence provenance. No tests or optimizations were rerun for this receipt.
