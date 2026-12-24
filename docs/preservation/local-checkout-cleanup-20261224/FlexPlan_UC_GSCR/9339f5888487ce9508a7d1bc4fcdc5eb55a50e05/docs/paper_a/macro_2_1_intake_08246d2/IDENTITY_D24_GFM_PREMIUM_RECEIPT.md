# D24 40% GFM premium cost delta

Review 1 registers three matched continuous positions, `D24-C-COST-BASE`, `D24-C-COST-G0-A1` and `D24-C-COST-G2-A1`. The same 40% premium applies to each of their GFM power and energy cost components. The published position alpha is null for BASE.

The independently read D24 case bytes have SHA-256 `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3`. In every one of the 24 original snapshots, 37 distinct GFM battery rows have 25 MW, 100 MWh and zero existing blocks. The raw records agree on the cost provenance `frozen_2040_EUR2025_P_plus_E`, 20% nominal premium, and rates 19,758.59100216229 EUR2025/MW/a for power and 10,128.316776565933 EUR2025/MWh/a for energy.

| Independent cost arithmetic | EUR2025/block/a |
| --- | ---: |
| Unmarked 25 MW × power + 100 MWh × energy | 1506796.452710650550 |
| Nominal 20% premium | 1808155.7432527806600 |
| Registered 40% premium | 2109515.0337949107700 |
| Increment | 301359.2905421301100 |

The calculations use exact decimal arithmetic on the source-declared rates. The corresponding Float64 terms are 1,808,155.7432527808 nominal and 2,109,515.0337949106 registered. The source price basis is the frozen study cost proxy. External empirical price qualification is outside this input check.

`RegisteredD24Premium.apply!(built)` reads and reconciles the existing annual investment and objective coefficients before changing exactly the 37 shared installed-count objective coefficients. The 24-hour dispatch, event and storage terms and problem rows use the same built model. A nominal profile hash and a scenario-delta hash identify each position. An objective-terms hash matches the common coefficient change across the three positions independently of their BASE/G0/G2 formulation profile. The premium may be applied once and only to the registered continuous nominal targets. No historic owner guard is broadened.

**Validation level** — Julia 1.11.5 syntax check and independent no-solve examination of all 888 source snapshot rows. Actual integrated coefficient readback and independent T-FREEZE remain separate. No optimizer was invoked.
