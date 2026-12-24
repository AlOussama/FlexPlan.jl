# D24-C-LOCAL-A1 exact SOCP qualification

The registered LOCAL condition, D24 input, continuous decision domain, cost and alpha 1 are retained. The exact edge-SOC lift uses the existing LOCAL integer builder with integrality relaxed, as in the registered continuous builder. The separate no-solve audit compares both builds in original variable coordinates before native Gurobi attachment and reopened-MPS readback. The frozen production runner and its original attempt directory are untouched.

The audit checks every original LOCAL PSD block for fixed symmetric nonpositive off-diagonals, exhaustive nonzero edges, signed SOC coefficients and reconstruction of each affine diagonal from its edge budgets. This is the domain of the already qualified closed-SDD equivalence. The scalar row multiset, original variable bounds and original objective are checked before inspecting the native readback.

P002 remains the original attempt. Its MOSEK call consumed 1461.6024498 s and returned `SLOW_PROGRESS`. The saved vector failed the original-model check. Its disposition is numerical inconclusivity. The exact remaining position budget is 338.3975502 s before the cumulative cap is applied. The original attempt remains in the original register.

Any alternate production attempt requires the explicit Owner exception, a separate attempt identity, a concrete independent execution freeze and current budget verification. The no-solve probe has no production entry point. An alternate result would require an independent replay against the original scalar constraints and LOCAL PSD blocks.

## Cost evidence from existing points

The independent transfer replay checks the original D24-C-LOCAL-A1 coordinates, objective, 105,089 scalar checks and all 888 original LOCAL PSD blocks. Both saved G1 and G2 points pass at the frozen tolerances. The tighter numerical ceiling is EUR2025 81,024,539,836.52602 annual-equivalent from G1. G2 gives EUR2025 81,145,573,328.91891. The original G0 attempt supplies no qualified endpoint. BASE fails LOCAL on all 24 system-hours. Its relaxation relationship supports a lower endpoint derived from a valid BASE lower bound. The available BASE figure of EUR2025 78,831,972,554.39827 is the solver-reported numerical bound and lacks exact dual certification. The two endpoints do not certify an exact interval or an optimality gap. The independent donor receipt SHA-256 is `423b547ae9b8aaFB33cde5687bd265b0ec6b68820afc7a8e14036aa3f2f8281b`.

## Qualification harness correction

No-solve probe 01 stopped before native attachment because the Julia top-level loop assigned to a soft-scope edge counter. Probe 02 sums the verified per-block edge counts outside the loop, reads back the native settings and uses 338.39755 s as the proposed native limit. Both logs stay under the E: evidence root. These are qualification attempts with zero production optimizations.

## Production disposition

Preserve P002 as the only production attempt for this position. Keep the independent G1 and G2 transfer points in the point ledger with numerical qualification. No alternate production allocation is made under the current Owner authorization. The original runner's frozen route and one-attempt guard remain applicable. The candidate probe does not constitute a production T-FREEZE.

## Native result

Probe 02 completed with zero optimizations. It matched all 888 original PSD blocks, 46,176 nonzero block edges and native cones, 58,827 original scalar rows, and 91,683 scalar rows including the lift. All 137,203 JuMP variables including the lift are continuous. Native coefficients, domains and settings passed readback. The reopened native MPS compared equal in binary64 native model coordinates. The probe used Julia 1.11.5 and Gurobi 13.0.3 with consumer baseline `f8a3761a1e65c04e9b832b17f413370f9401e472`.

| Artifact | SHA-256 |
| --- | --- |
| Prepared D24 case | `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3` |
| Probe script | `8449bd6c1fb7d48d621c72764ea2dfc05c29ec6d37a615a3e8844352bba8bd2d` |
| `D24_C_LOCAL_A1_SOCP_NO_SOLVE_02/receipt.json` | `a1e675371486d458e5b0c9a48d7b297b2263784600b5a2f964747a324bf13a54` |
| `D24_C_LOCAL_A1_SOCP_NO_SOLVE_02/g3_actual_native.mps` | `6380a89dd9ffa287b181db8d30edd5b2892deeddda16de77ff0111138cdaf375` |
