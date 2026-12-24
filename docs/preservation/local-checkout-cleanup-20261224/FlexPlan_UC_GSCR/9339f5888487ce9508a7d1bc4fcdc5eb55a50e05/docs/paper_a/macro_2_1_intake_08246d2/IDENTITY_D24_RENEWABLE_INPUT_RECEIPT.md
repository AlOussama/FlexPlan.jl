# D24 incremental renewable input qualification

**Evidence level** — Actual pinned inputs parsed and checked without an optimizer. The helper implements the input portion of the archived weekly runner's incremental wind/PV model. This receipt does not qualify model attachment or production execution.

| Artifact | SHA-256 |
| --- | --- |
| `scripts/paper_a/RegisteredD24Renewables.jl` | `8b3df56eeab6a813b24f8c63bba33a69eb059da29f430fc39d93c3dee3fd153b` |
| `generators.csv` | `20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8` |
| `generators-p_max_pu.csv` | `45336cff93e75ffc9a1a5aae2bc3e8ad8f7054b2f8bcb267d25607c73cc45f46` |
| `snapshots.csv` | `1dbf7e7d9522f6e43223b21a9e3a4a9a1c9314ef4866897a632c26512d95ddd4` |
| `paper_a_2040_cost_bridge_candidate.csv` | `ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5` |

The native files are under `D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv`. The tariff bridge is under `E:/ResearchResults/FlexPlan_UC_GSCR/DEV01_20261109_01/public-cost`. Byte pins and project and price semantics come from `E:/ResearchResults/FlexPlan_UC_GSCR/TECH_FULL37_FIVE_WEEKS_RE50_20261115_01/run_common.jl`. The selected native CSV rows are 1273–1296, with zero-based keys 1272–1295. The source timestamps match 2013-02-23 00:00:00–23:00:00 in hourly order.

| Carrier | Projects | Existing MW | Sum of native addition upper bounds, MW | Availability range | Investment EUR2025/MW/a | Marginal EUR2025/MWh |
| --- | ---: | ---: | ---: | --- | ---: | ---: |
| onwind | 37 | 180875.046087095 | 8588006.814338889 | 0–0.9817366067589176 | 120717.10992561084 | 0.015 |
| solar | 37 | 152969.72121180448 | 10414468.05025689 | 0–0.6189712517402917 | 40441.71229777853 | 0.01 |

The native file defines each incremental capacity upper bound as `p_nom_max - p_nom`. The 74 projects have unique asset IDs and one project per carrier per bus. The bridge uses its registered 2040 costs expressed in EUR2025. The original bridge retains `candidate_not_empirical_qualification`; this input check provides no external empirical cost calibration.

**Validation** — Julia 1.11.5 and CSV 0.10.17, `--startup-file=no --compiled-modules=existing --project=.`. Eight checks passed. They verified both boundary timestamps, project count, exact availability roster, capacity arithmetic, 24-hour availability mapping and rejection of an off-by-one chronology or substituted bridge file. The loader hashes the same byte buffer that it parses. No supplied input bytes were changed.

Use `RegisteredD24Renewables.load_inputs(native_csv_dir, cost_bridge, data["paper_a_registered_d24"])`. The returned `projects` carry asset ID, bus, carrier, original MW, rating limit, maximum additions, hourly availability and CAPEX/marginal rates. `stamps` and `source_hashes` are available for downstream case binding.
