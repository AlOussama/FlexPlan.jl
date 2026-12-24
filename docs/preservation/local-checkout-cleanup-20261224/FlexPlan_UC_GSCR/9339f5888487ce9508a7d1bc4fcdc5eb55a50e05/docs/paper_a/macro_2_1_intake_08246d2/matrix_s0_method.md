# S0 saved-state reconstruction

The Python observer in matrix_s0_original_affine.py uses the frozen independent GOLD original replay at SHA-256 715d446675b3f838f1bec455e16e2ff1c25d3bc3383951c9a9b7f072364abe9e. The archive is opened read-only. An in-memory observer is inserted at the reconstruction of B/P/M. Original replay diagnostics and source digest binding are required. The observer independently matches B0 against the embedded matrix and verifies isolation of AC islands via the original receipt. Existing G2 strength files, when present, are secondary evidence compared against reconstructed original-coordinate B, p and M at alpha 1.

For each saved state, the observer checks each LOCAL block including zero exposure, the global PSD condition, and G1/G2 on the symmetric Z domain. Spectral tolerance is 1e-8 times max(1, matrix norm). Row tolerance is 1e-7 after scaling by max(1, |B*r|, |alpha*p*r|), with 1 used instead of r for G1. The r is the original fixed positive vector in the physical bus order. LOCAL's normalized inverse quantity is evaluated on each eligible island. A system-hour summary takes the minimum of defined ratios on eligible islands. G0 is the direct PSD condition. No G3 solver run or G3 certificate is inferred from this diagnostic. The original archive's point acceptance and active model constraints remain at their historical tolerances.

The output holds one state row per registered alpha and island-hour plus an all-islands system-hour view. Each pair's four pass/fail counts come from the intersection of their eligible states. Undefined statuses are excluded from that pair's denominator and not counted as false. The output retains separate minima for raw M and normalized gamma-alpha and carries the underlying timestamps. Schur complement range and PSD checks gate normalized gamma. An unresolved numerical complement rank produces N/A. The analytic two-bus LOCAL-pass/G0-fail example, singular Schur complement with valid and invalid coupling, negative complement, zero exposure, and joint eligibility controls passed.

Scope is the historical DCP original-coordinate diagnostic and the associated saved-state inventory. It neither issues new acceptance of historical points nor serves as an independent replay of a public benchmark. P/Q results belong to a distinct archived model identity. The companion exclusions preserve historical negatives, no-primal attempts and reuse-equivalent donor states. Operational bus/asset data, public rights and complete schema validation are separate requirements. No optimization was invoked.
## Reproduction

Use Python 3.12 with NumPy and the local archive roots. Pass a fresh writable
output path on E: for each command. The full paths below are the current
archive locations.

```powershell
$archive = 'E:/ResearchResults/FlexPlan_UC_GSCR/PAPER_A_BUNDLE_20261123_GOLD01'
$intake = 'D:/Projekte/Code/FlexPlan_UC_GSCR/docs/paper_a/macro_2_1_intake_08246d2'
$python = 'C:/ProgramData/anaconda3/python.exe'
$env:OPENBLAS_NUM_THREADS = '1'
& $python "$intake/matrix_s0_original_affine.py" $archive $intake 'E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2_S0_WITNESS_02'
& $python "$intake/matrix_s0_original_affine.py" $archive $intake 'E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2_S0_WITNESS_M2_02' SGOV145-WK08-70-M2-LP
```

The commands name the actual output roots for provenance. A replay must use fresh directories because the CSV writer uses exclusive creation. The first G2 two-state pilot was successful. The first M2 diagnostics attempt failed before producing any diagnostic state because the historical oracle selected the old profile format for the M2 method. The explicit live-profile adapter then completed and matched the historical per-family original constraint counts. It preserved the first attempt directory. These are postprocessing attempts with zero production solver time.
## Completed scope

The two replays exited successfully and the independent export parser recomputed all joint counts from the saved rows. The companion manifest binds 14 registered DCP weekly runs and the additional qualified historical M2 continuous state. Each run has 4,032 state rows, giving 60,480 total, and there are 8,640 aggregate rows. The system-hour worst-case summary binds normalized and raw worst states separately, resolving ties by earliest timestamp and stable island ID. The three archived G2/M2 matrix files reconcile with independently reconstructed original-coordinate B, p, M to within 9.095e-13 pu. The full trace and cross-feasibility tables remain on E:.

At alpha 1, the archived G2 continuous and mixed-integer points pass G0 and G2 in all 168 jointly eligible system-hours. G1 fails in 81 and 116 of those hours, respectively. The archived M2 continuous point passes G0 and G1 in all 168 jointly eligible system-hours, and G2 fails in 79. These numbers describe the saved states and their original model coordinates. No new cost conclusion follows from them.
