# Synthetic two-period planning and unit-commitment benchmark

The executable example reuses the FlexPlan test fixture `test/data/case2/case2_d_strg.m` and its synthetic AP2 setup. The repository's BSD 3-Clause license applies. The benchmark reads no Full37 or other restricted datasets, calls no optimizer, and requires no solver license.

From the repository root with the tracked Julia 1.11 lock instantiated, run:

```powershell
julia --startup-file=no --compiled-modules=existing --project=. --compile=min -O0 scripts/paper_a/benchmark_two_period_planning_uc.jl
```

| Formulation | Installed thermal blocks | Thermal startups by period | Objective |
| --- | ---: | --- | ---: |
| BASE | 0 | 0, 0 | 600.0 |
| G0 | 2 | 2, 0 | 1870.0 |

Each period has 100 MW demand and an effective dispatch weight of three. The thermal block is 25 MW, with 2.5 MW minimum dispatch per active block, initial online count zero and weighted startup cost 100 per block. Storage energy is fixed to isolate the interaction between renewable dispatch, source contribution and commitment. The strength proxy uses a fixed GFM contribution of 1/10, a thermal contribution of 3/4 per online block and a GFL exposure of 8/25. The second bus contributes no source or exposure. The exact G0 Schur condition at threshold four is `1/10 + 3n/4 - 4(8/25) >= 0`, so feasible integer online counts are 2, 3 and 4. Nonnegative investment, startup, shutdown and thermal dispatch costs give a lower bound attained by installing and starting two blocks and keeping both online. BASE serves demand with renewables at both periods and attains its dispatch lower bound with no installation or commitment.

The executable constructs both actual JuMP models, checks all constraints against the analytic point using absolute tolerance `1e-8`, and compares the actual objectives with the independent arithmetic above. The author run on Julia 1.11.5 returned exit 0 and printed both expected outputs. Independent clean replay is a separate qualification step.

| File | Verified local SHA-256 |
| --- | --- |
| `scripts/paper_a/benchmark_two_period_planning_uc.jl` | `4ce798f684e392c9dbe819eb39584efce457a8164021c1fc4937b29486fb2b63` |
| `Manifest-v1.11.toml` | `89e4a3323bd8991280d7cac72b9f5fa4941765934201a70fc301b1097d3caa83` |
| `Project.toml` | `30efd0627fd65a4ef11944e75b669bed0279c1b10ff72f802c66a0da86ceb25e` |
| `test/paper_a_fixtures.jl` | `14983fe8df069b89afe4d114ebc6f268af795dde733a7d10260c802190291974` |
| `test/uc_gscr_block_test_utils.jl` | `3ffd04c08a731471984a7a2bb63ecafc02b8832c9bfb0990e093d4e486ecb43d` |
| `test/data/case2/case2_d_strg.m` | `b7efd7234cffb84ac05e17f1f956a18f0b7e867b53036839fe3120e2f9a2fd95` |
