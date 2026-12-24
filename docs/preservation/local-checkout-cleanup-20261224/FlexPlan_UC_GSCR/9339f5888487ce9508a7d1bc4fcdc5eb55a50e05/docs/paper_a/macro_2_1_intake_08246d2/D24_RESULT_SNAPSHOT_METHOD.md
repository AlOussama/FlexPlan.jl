# D24 result snapshot

The read-only aggregator `audit/d24_result_snapshot.py` creates a new output directory for each snapshot. It creates no attempt, optimizer or replay. Use Python 3.12 with these three arguments in order.

1. The canonical production root `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2`
2. The intake directory containing the 52-position register and publication source requirements
3. A new output directory under the canonical E: root

The resulting `snapshot.json` binds the seven tables by SHA-256. The actual case and solver tables use each attempt's own freeze, including attempts before the independent export rebind. The attempt table distinguishes completed solver termination from an active or interrupted reservation. The numerical point and bound table preserves the reported precision and exact-bound fields without granting scientific acceptance. The custody table keeps the two BASE recovery versions distinct, including the physical-cost verifier's source and the later corrected flow/curtailment export. Historical S0 and S5 files are rehashed against their earlier typed source records without replay.

The publication table retains the prior evidence status and lists newly observed source families, outstanding source families and positions separately. Observed files can still require independent scientific qualification. A running sweep can be resnapshotted once a new termination or verification receipt exists. Earlier snapshot files remain intact.
