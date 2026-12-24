# Scoped D24 native readback

The entry point is `scripts/paper_a/probe_registered_d24_native.jl`. It verifies native scalar rows, column bounds and integrality, and objective attributes in original JuMP coordinates without invoking a solver. It exports the actual attached artifact and hashes it, reopens Gurobi MPS or the MOSEK task and checks the observable native model. G3 SOC verification uses the R3 native certificate helper. MOSEK PSD verification uses the independent R3 exact binary-rational saved-task verifier. The attachment result is separate from numerical conditioning, scientific qualification and T-FREEZE.

All raw evidence is under `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2`. Raw logs contain local solver license context and stay local.

| Native readback attempt | Disposition |
|---|---|
| `D24_NATIVE_BASE_LP_01` | Attached Gurobi. Initial comparator rejected differing scalar signatures before the affine interval bridge had been accounted for. Log SHA-256 `8ddc9c7d6a0b86744627e13e51cd7ba00c87990293c6088e596802d88cde0f02`. |
| `D24_NATIVE_BASE_LP_02` | All 57,579 noninterval original rows matched exactly. The remaining 1,248 original angle-difference intervals appeared as 1,248 introduced equality rows with bounded slack columns. The comparator rejected those structural changes. Mismatch JSON SHA-256 `3559605ecd5daf0657b7230d424660b475f76dce2a3ff356cd3fe13a90033864`. |
| `D24_NATIVE_BASE_LP_03` | **Scoped native transmission PASS**, Gurobi 13.0.3, exit 0. Verified 58,827 original rows including 1,248 exact interval slack projections, 44,851 original variable domains, and all 12,750 objective terms and constant. Reopened persisted MPS has equal binary64 coefficient values, bounds, objective and senses. |
| `D24_NATIVE_G0_SDP_01` | Persisted MOSEK G0 task and independent PSD PASS at α=1. All 24 order-37 matrices and 16,872 triangle coordinates matched. Interrupted the still-active scalar readback after approximately eight minutes. Preserved the completed PSD proof and task. |
| `D24_NATIVE_G0_SDP_02` | **Scoped native transmission PASS**, MOSEK 11.2.6, exit 0. Readback from the saved task verified all 58,827 original rows, 44,851 original continuous variable domains and all 12,750 objective terms and constant. Independent verifier for the same task SHA passed 24 order-37 PSD blocks and 16,872 packed positions. |
| `D24_NATIVE_G3_MISOCP_01` | **Scoped native transmission PASS**, Gurobi 13.0.3, exit 0. Verified 59,715 exact original scalar rows, 47,347 original variables including 16,217 integer columns, 1,248 exact angle interval projections, 1,248 native SOCs, 888 node rows and 2,496 nonnegative edge budgets. Reopened persisted MPS has equal binary64 values, domains and objective. |

The Gurobi bridge check only consumes an interval when its continuous slack has exact unit coefficient, finite bounds, zero objective coefficient and no other linear or quadratic incidences. Projected endpoints must exactly equal the original interval as binary rationals. A single-row native fixture also verified that the default bridge maps `-1 <= 2x <= 1` to `2x - s = 0`, `-1 <= s <= 1`. The corrected comparator retains this default route.

| Completed evidence | SHA-256 |
|---|---|
| BASE-03 persisted MPS | `9a57f52e2ac3be2e81c6403605659e9d238ab91fe902716f2e33022ada208988` |
| BASE-03 native receipt | `7add388902b6b1913718a8887bb4cf6f176d77ff775b702ead1e7ece5c53fa9a` |
| G0-01 MOSEK task | `401f4b616bbfd1303baadda08724b4f4140ce7915589c403cafee3f850dd3e0d` |
| G0-01 independent PSD verifier receipt | `01133a04c7c2783ae27d1ee70bb57526cfa39b086ac97b978d74d6a8090610a2` |
| G0-01 launch-source snapshot | `01fc8ab40e911a0a6ae830ee2283237fa22bc684f08246a3d5ef130ac1d42e1c` |
| G0-01 exact objective conditioning eligibility | `d5c993ea29e7272b4a55e546367175d7db1c158d2cdbe1f3e8c940432b5b2c85` |
| G0-02 MOSEK task | `b15d09de094618da8a3e574c37a940dedadb57614370454c6b1e00b7c7ee9415` |
| G0-02 native receipt | `a84c45c6b71106d812beb4b776b28b51262f740ab69d60aa90d1487c3aa8d2f1` |
| G0-02 independent PSD verifier receipt | `410bb111b3c414ab12ed2c2bc481d00edaef5a93f9b7ef5105e157ffa79a379a` |
| Integer G3 persisted MPS | `1eb7e2723c5d9239d8f0b941e8f5a552ed9341b514ad6f7e2873e69c3ee67ac5` |
| Integer G3 native receipt | `0a24403ee6498db83c9033bb260e379dbbc118fd11cee5046a41fee4fb0cf045` |
| Integer G3 C-API verifier receipt | `8b0626af4854eb6387d1d9104ac4aebafa1f0b3db11e87a66abd7b26073a2256` |

The BASE-03, G0-02, and integer G3 verified objective SHA-256 values agree at `2310c46786a2deb1a0e6a1613e53a97a49faa2301b1998244937f809d70d8809`. G0-01 and G0-02 expected PSD exports agree byte for byte. Each native PSD proof is bound to its own persisted task.

The actual G0-01 unscaled task issued large-objective warnings. Its nonzero absolute coefficients range from 365 to 117,292,750.00000001. The existing R3 `condition_objective` accepted divisor 8192 with multiplier 1 and a resulting coefficient range of 0.0445556640625 to 14,317.962646484377. The explicit binary-rational backmap verified each of the 12,750 coefficients and the constant. This is an eligibility proof for the saved G0-01 objective. It does not qualify the numerical behavior of a conditioned solve or a separately conditioned native task.
