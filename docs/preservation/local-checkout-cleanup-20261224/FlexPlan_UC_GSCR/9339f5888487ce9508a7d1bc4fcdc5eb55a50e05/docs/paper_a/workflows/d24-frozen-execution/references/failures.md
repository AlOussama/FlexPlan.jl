# Observed failures and recovery

Preserve the original evidence and record the failed stage, exact source and input pins, earliest error, whether an optimizer was invoked, time consumed, correction, next allowed action and outcome. Use new output identifiers for retries of an authorized technical stage. Keep receipt scope explicit.

| Observed issue | Diagnosis and validated correction |
| --- | --- |
| D24 BASE build rejected mismatched root and snapshot Full37 variant | Mirror the authenticated variant metadata on retained snapshots before deriving the new profile. The original KW08 bytes stay immutable. |
| Owner path rejected continuous D24 build | Apply the historical ordered relaxation. Construct original grouped UC and cyclic-storage rows in the integer builder, then relax integrality for the continuous domain. Leave case identity, objective and rows intact. |
| Canonical weekly preparation took excessive time | Keep the exact authenticated weekly input digest and independently verified projected parent hash. Materialize and verify the 24-h slice once. Reuse its exact raw digest for subsequent technical probes. |
| Gurobi BASE native row comparator found 1,248 missing intervals | The default bridge introduces 1,248 equality rows with a distinct bounded slack. Check unit slack coefficient, unique incidence, no objective/conic role and exact projected endpoints. With this treatment the persisted MPS and original scalar rows passed. |
| Identical MOSEK tasks had different raw archive hashes | Archive timestamps changed. Keep each raw hash. Compare exact regular-member content and verified native semantics using the canonical SHA-256 tree. Check scalar and PSD transport independently. |
| Original physical replay control failed before testing | The script tried to assign Julia's imported `Base.values` name. Rename the local variable. The corrected no-solve control covered all 24 hours and matched the reconstructed stamp and exposure diagonals. |
| First D24-C-BASE solve finished `OPTIMAL` but export failed | The full primal, bound record and termination survived. AP3 extraction returned a dictionary whose inferred value type rejected the text run ID. Allow a heterogeneous top-level dictionary and reuse the same extraction with an explicit saved-point evaluator. |
| First recovered operation table omitted AC/DC flows and included non-wind/PV curtailment | Export both original terminal-flow axes and restrict curtailment fields to declared wind/PV carriers. Recovery-02 produced 2,280 terminal-flow rows and no non-wind/PV curtailment entries. |

## Recovery decision

- **Optimizer never called.** Fix and retest the affected preparation, model-build, transport or export step. Reuse unaffected receipts. A no-solve probe can be repeated when it verifies a specific repair. Keep every prior status and its raw evidence.
- **Optimizer called and primal preserved.** Keep the attempt consumed. Rebuild from the original spec and point digests and independently match the original model and map. Write a separately identified, hash-bound recovery. Do not replay the optimization to regenerate tables.
- **Optimizer called and unavailable or unusable primal.** Record the negative, limited or missing outcome. Keep the rest of the admitted scope eligible subject to shared freeze checks. Additional production repetition requires a controlling change to the one-attempt contract.
- **Source changes after freeze.** Pause affected work. Have the independent reviewer verify the delta, eligible cells and unchanged prior receipts. Carry forward the immutable attempt history and actual time used in the replacement freeze.

## Replay an interrupted export

Use the historical freeze recorded in the consumed attempt for recovery. Use the current independent freeze for subsequent production. The recovery command takes nine arguments:

```text
julia --project=. --startup-file=no scripts/paper_a/recover_registered_d24_export.jl
  ORIGINAL_FREEZE ORIGINAL_FREEZE_SHA PREPARED_CASE SOURCE_CSV_DIR COST_BRIDGE
  ORIGINAL_ATTEMPT_DIR ORIGINAL_POSITION_SPEC_SHA ORIGINAL_FULL_PRIMAL_SHA NEW_E_OUTPUT_DIR
```

Run the command on one line. The attempt directory supplies `position_spec.json`, `full_primal.csv` and `attempt.json`. Verify `recovery_receipt.json` against the attempt and the new outputs. Pass the original spec and primal digests and the recovered coordinate-map digest to the independent replay command. An earlier terminal attempt satisfies the execution-order check even if its tables are missing. Track that export separately until recovered or explicitly qualified as missing. A defect shared by later cells still requires independent review of the correction before those cells run.

The BASE recovery retained the same primal SHA-256 `8f2342372e72d2c59ab60d68d9170b9a8146356df302083880ac5923701ec42a` and the first 44.0942201 production solver seconds. The independent original replay passed 104,201 rows. The corrected source was frozen at `f8a3761a1e65c04e9b832b17f413370f9401e472`. These are observed facts for that incident and do not grant production authority for any other position.
