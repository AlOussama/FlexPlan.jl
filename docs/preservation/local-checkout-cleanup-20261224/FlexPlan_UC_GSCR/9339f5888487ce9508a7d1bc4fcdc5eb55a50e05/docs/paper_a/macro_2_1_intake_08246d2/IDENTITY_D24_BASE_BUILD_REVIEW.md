# D24 BASE model build review

**Scope** — Review of the actual BASE continuous and mixed-integer JuMP build receipts and an independent original-input arithmetic check. The build receipts are `E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2/D24_BASE_BUILD_06.log`, SHA-256 `101473cd763b79ab9119348fcf67dacbd714c3cf46fd9eb1359b910128c2abb0`. No new model build or optimization was invoked by this review.

| Check | Observed result |
| --- | --- |
| Prepared chronology case | Verified the local file SHA-256 `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3` against the two build receipts. Both used variant profile SHA-256 `b1117698a3391d9b752bcd078eec438b9601132623bc7ef4d211d22a2f4243e8`. |
| BASE semantics | Both receipts report BASE and null reported alpha. The build source selects `NoGSCR()`, whose finalization builds exposure diagnostics with no active system-strength rows. Each receipt has only linear affine row types and variable constraints. |
| Domain parity | 44,851 variables in both modes. All logged row and bound counts match except 16,217 integer attributes in the mixed-integer model and zero in continuous. Both use the same builder with relaxation applied after the common model is attached. |
| Day demand | Independent sum from all in-service original loads, using 100 MVA and 24 unit-hour snapshots, gave 9,678,151.429418920 MWh. Both build receipts report 9,678,151.429418923 MWh, a difference of 3.73e-9 MWh. |
| Renewable quota | The original data contain 2,376 native eligible generator-hour terms and the extension supplies 1,776 added terms. Each dispatch has the positive 100 MWh per p.u. coefficient under the verified unit hourly weights. The source adds a single 70% lower-bound row, with independently expected RHS 6,774,706.000593243 MWh. |
| Objective assembly | Source review confirms the archived weekly structure of one investment charge plus annualized generation, storage-discharge, and startup/shutdown costs. D24 applies the registered factor 365 to operating and event costs. Actual objective coefficient readback is pending. |
| PowerModels reference warning | The seven named angle references are each in a different original AC component. The original 52 active AC lines repeat at all 24 hours. The warning about multiple reference buses does not by itself identify an AC component with more than one reference. |
| UC and storage inputs | Original chronology exposes 109 thermal commitment devices with zero initial online counts. All 121 native storage entries are declared cyclic at the first selected hour, including 74 battery entries with the annual cyclic flag. No candidate-storage row exists in the parent. Existing registered UC and storage builders are reused. |

The receipts qualify the scope of a JuMP build and inventory. The quota calculation above is an independent source-level expectation and the build log does not emit its actual normalized row. This review has no row-by-row or native model coefficient readback, exact-route qualification, feasible point, solver evidence or T-FREEZE disposition.
