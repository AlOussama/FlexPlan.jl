# Independent D24-C-LOCAL-A1 continuous SOCP qualification

**`PASS_SCOPED_EXACT_CONTINUOUS_SOCP_NATIVE_TRANSPORT`. Target execution `T_FREEZE_HOLD`.** Reviewed against tracked-clean consumer `f8a3761a1e65c04e9b832b17f413370f9401e472`. I did not build a model, invoke an optimizer, edit a frozen tracked script or issue an execution gate.

The original continuous LOCAL transport uses 888 MOSEK order-37 PSD blocks with 624,264 independently checked packed entries. Its exact frozen input case SHA-256 is `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3` and original LOCAL profile SHA-256 is `7b5f3cbb397f03eb21affcec21e06639c93f1c923f26786666c052fda6f4b197`. The existing integer LOCAL receipt supplies separate exact SOC formation/readback evidence and does not by itself establish continuous domains.

At those same source/profile pins, the new audit compares the original continuous PSD model with the exact-edge LOCAL implementation after integrality relaxation. It checks every original variable domain, objective coefficients and constant, 58,827 shared scalar rows, fixed symmetric-Z structural edges in every block, SOC coordinates and each reconstructed PSD diagonal. The 888 block decompositions have 46,176 cones, 32,856 node rows and 92,352 nonnegative edge budgets. The Gurobi 13.0.3 readback verifies actual transport and persisted MPS binary64 reopen equality. Probe 01 stopped on a Julia soft-scope counter in the audit harness. Probe 02 corrected the harness and completed with `optimization_performed=false`.

I separately parsed the persisted MPS. It has 276,979 native columns and 46,176 quadratic-constraint sections. It has **zero integer markers and no integer, binary or semicontinuous bound types**. The 137,203 mapped original and exact-lift variables, 1,248 interval slacks and 138,528 conic bridge auxiliaries account for all native columns. The scoped pass covers this exact model transfer, not convergence, an incumbent or endpoint quality.

| Local artifact under `D24_C_LOCAL_A1_SOCP_NO_SOLVE_02` | SHA-256 |
|---|---|
| `receipt.json` | `a1e675371486d458e5b0c9a48d7b297b2263784600b5a2f964747a324bf13a54` |
| `g3_actual_native.mps` | `6380a89dd9ffa287b181db8d30edd5b2892deeddda16de77ff0111138cdaf375` |
| `native_columns.csv` | `2fc1bd273b6ab2cb3a26aaadcbaad22f485072e990a3918146fd926baa57bb88` |
| `g3_actual_native_verdict.json` | `3abc9bc0a17e0f8cabb12c74630edcc9d7a7cbf0995d95d9f148e27f4c53a767` |
| `audit/d24_local_socp_no_solve.jl` | `8449bd6c1fb7d48d621c72764ea2dfc05c29ec6d37a615a3e8844352bba8bd2d` |

The receipt confirms the actual settings match, including one thread, seed 20261020 and diagnostic 338.39755 s. The original reserved, consumed D24-C-LOCAL-A1 MOSEK attempt remains under `attempts/D24-C-LOCAL-A1`, with status SLOW_PROGRESS, 1,461.6024498 solver-wall seconds and unqualified point/bound. The remaining approximately 338.3975502 s under its original cap is not authority to repeat the same scientific target through this alternative native route.

A target-execution freeze requires an explicit Owner exception authorizing a second attempt for this exact target, scope and route with preserved first-attempt and cumulative accounting. It also requires a narrowly amended, tested canonical runner and replacement independent execution freeze. The current frozen runner deliberately selects MOSEK for continuous LOCAL and rejects an existing attempt slot. No alternate directory or position ID may bypass that guard. Until both conditions are met, the no-solve technical pass admits no production run.
