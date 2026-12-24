# Macro 2.1 chronology intake

Authority is Review 1 and assignment 33 at research-map commit `08246d200da195f04e0bf07805f7296d54fbf426`. This receipt covers chronology selection inputs and the historical short-study exclusions established so far.

| Historical source | Identity discriminator |
| --- | --- |
| `reports/pypsa_elec_s_37_24h_gscr_study.md` and `reports/pypsa_elec_s_37_24h_small_capexp.md` | The reported case is `elec_s_37_24h_from_0301`. Preserve the recorded infeasible modes and study limits. There is no verified match to the registered KW08 q70 common case. |
| `reports/paper_elec_s_37_campaign_dryrun_24h` | The 24-h run configuration specifies `short_horizon_relaxed` storage and operating factor 364.0, which differ from the registered cyclic boundary and factor 365.0. |
| `reports/pypsa_24h_gscr_sensitivity_study.md` and related calibration, feasibility and UC reports | They cite the `base_s_5_24snap` source. |
| `reports/ap3_runs/20261020_macro/suite_final/reference_24snap/case_manifest.json` | The snapshot sequence starts 2013-03-01 at three-hour spacing. Its cost provenance states legacy price basis and 2050/2020-currency BESS data. Preserve AP3 outcomes as historical evidence. |

The weekly q70 G2 case used for deterministic fallback scoring is `E:/ResearchResults/FlexPlan_UC_GSCR/TECH_FULL37_KW08_RE70_STRENGTH_COMPARISON_20261118_01/CASES/G2/case.json`. Its SHA-256 `c154322ea868313405ac7be70c541ad87839bbb070ac2fa556f18c1d2547e2d5` matches its sibling receipt. The receipt binds the canonical weekly AP2 parent `c03dfc3cd78d68e0aeb8fb6875a3875e71db5d2c2efd8d680ba1904f95a79cfe` and specifies only formulation and variant-digest changes.

Located and verified the canonical parent bytes at `E:/ResearchResults/FlexPlan_UC_GSCR/TECH_FULL37_840H_RE50_GFM_FROZEN_E_20261117_01/AP2_SOURCE_VARIANTS/week_8/derived_case.json`. Independently recovered the seven passive matrices from original branch impedances and charging using the 100 MVA base, all 37 original buses and no elimination, fixed shunts, fixed sources or angle-reference admittance. Maximum absolute error versus the embedded original B0 was 5.684341886080802e-14 pu. Island 1 gave −27.067155509300974 pu with charging and 5.719284172170248e-14 pu in the series-only diagnostic. The series-only value is a diagnostic for the negative eigenvalue's origin. The case's unresolved historical grounding descriptor is retained. [Island evidence](IDENTITY_PARENT_ISLANDS.csv)

Verified 168 consecutive unit-hour snapshots for 18–24 February 2013 and a case and per-snapshot base of 100 MVA. For each of the 99 native wind/PV assets, multiply the fixed existing nameplate `n0 * p_block_max_MW` by the snapshot availability `a_res`. The asset-keyed nameplate vector is identical at every snapshot. Sum the resulting potential in MWh and divide by the day's active demand energy. Active demand uses `pd * baseMVA` for in-service loads. The seven scores and input hashes are in [IDENTITY_KW08_DAY_SCORE.csv](IDENTITY_KW08_DAY_SCORE.csv). The maximum is **2013-02-23**, with 2,027,307.2181310828 MWh of fixed-fleet wind/PV potential and 9,678,151.429418918 MWh of demand, yielding 0.20947256642096201. No tie occurred.

This is the fallback chronology candidate. Its 24-h variant, original-model checks, no-repeat disposition and independent T-FREEZE must still bind the actual production target. No optimization was invoked for this receipt.

## Historical run identity

The 14 registered DCP weekly points were joined to the original replay index and individually verified against the archived replay and primary source hashes. All 116 source references matched, including actual case, primal and ordered coordinate bytes. The existing independent result qualification is reused at its original scope. [Weekly identity ledger](IDENTITY_KW08_ARCHIVED_RUNS.csv)

The AP3 selected-run index contains 162 entries, including 124 optimal, 36 infeasible and two numerical inconclusive. All 126 linked available solution files were hashed. The absent solution files are precisely those referenced by the 36 infeasible entries. Their attempt records remain available in the original index. [AP3 attempt ledger](IDENTITY_AP3_ATTEMPTS.csv)

The historical q70 DCP weekly G3 integer profile contains 111,401 discrete variables. No executed exact integer result was located. The historical continuation reports that the integer optimization did not start behind the original-point review gate. The eight distinct negative G3 evidence entries in `04_g3_attempts.csv` remain archived. Eligibility for any new week attempt remains conditional on the accepted short integer G0 result and its gap, scientific necessity and final no-repeat check.
