# Independent T-FREEZE delta evidence

This evidence supplements `INDEPENDENT_T_FREEZE_HOLD.md`. It is a read-only evidence check without a solver, native attachment or model build. The three completed native transport receipts can be retained as scoped evidence. See [native readback](D24_NATIVE_NO_SOLVE_READBACK.md).

I independently rehashed each native artifact and column-map CSV and matched both hashes to its corresponding receipt. All three receipts report `optimization_performed=false`.

| Receipt | SHA-256 of receipt | Scoped transport |
|---|---|---|
| BASE LP 03 | `7add388902b6b1913718a8887bb4cf6f176d77ff775b702ead1e7ece5c53fa9a` | 58,827 original scalar rows and 44,851 original columns. Includes exact interval projection and MPS reopen. |
| G0 SDP 02 | `a84c45c6b71106d812beb4b776b28b51262f740ab69d60aa90d1487c3aa8d2f1` | 58,827 original scalar rows and 44,851 original columns, plus independent task-bound PSD proof. |
| G3 MISOCP 01 | `0a24403ee6498db83c9033bb260e379dbbc118fd11cee5046a41fee4fb0cf045` | 59,715 original scalar rows, 47,347 original columns, 16,217 integer columns, 1,248 SOCs. Includes native MPS reopen. |

## Fresh MOSEK task identity

The local `D24_NATIVE_G0_SDP_01/native.task.gz` and `D24_NATIVE_G0_SDP_02/native.task.gz` retain raw custody SHA-256 values `401f4b616bbfd1303baadda08724b4f4140ce7915589c403cafee3f850dd3e0d` and `b15d09de094618da8a3e574c37a940dedadb57614370454c6b1e00b7c7ee9415`. Direct Python `tarfile` inspection found 39 regular-file members with identical names, lengths and content SHA-256. All 39 member modification times differ, and the first decoded byte difference occurs in the first TAR member timestamp field. The same mathematical native task can therefore fail a raw archive SHA equality check after regeneration.

Sorted regular-file members encoded as UTF-8 lines `name TAB decimal_size TAB lowercase_member_SHA256 LF` give identical canonical payload SHA-256 `c7c74d7979c936f154e1f2c3973548c00bc36e7888ef94e59399fce2d4e36344`. To use this representation in admission, reject duplicate member names and non-regular entries, independently verify the complete contents, preserve the raw hashes, and bind the permitted native settings separately. This is an observed two-file equivalence result. It does not qualify an executable admission implementation.

## EXP connection evidence delta

The historical G2 integer `renewable_projects.json` under `TECH_FULL37_KW08_RE70_SEQUENTIAL_CONDITIONED_20261120_01/03_G2_MILP/G2/integer` has SHA-256 `45e5ac5e35399e8b0235d0ebd81605b99b50fc6981904a468aa6cce65cf34583`. All 74 entries contain availability, bus, CAPEX, carrier, existing MW, project name, modeled native capacity limit and snapshot IDs. They contain no project-level credited connected rating or approval at the strength plane.

An exact name join to prepared D24 snapshot 1 yielded 73 original onwind/solar generator matches. Every matched original has `a_conn=1` with provenance `explicit_study_full_connection_assumption`. Project `AL1 0 onwind` has no associated original onwind/solar generator. The existing-asset assumption does not establish a connection-qualified incremental rated quantity for all 74 projects. Keep the two EXP positions explicitly blocked while no binding source qualification is available.

At commit `72600b6`, the builder refuses `incremental_nameplate` and the incremental expansion helper retains availability-weighted exposure. The older two exploratory EXP build records remain historical no-solve diagnostics. The new source does not admit EXP.

## Original coordinate replay and D24 source input export

At `72600b6`, the 9-assertion fixture covers fail/pass behavior for a scalar equality, integrality, packed-triangular PSD constraints and negative primal coordinate files. This is a bounded verification of regenerated JuMP row semantics. It does not supply new-solve evidence or validate spectral reconstruction from independently sourced matrices. The spectral helper uses the same rebuilt regional model and exposure expressions. A production point still needs authoritative position/gate, source and variable-map bindings and separate physical reconstruction from original inputs.

I independently rehashed the two local P02 input-source tables in `D24_PUBLICATION_INPUTS_01` and matched the completed receipt. `bus_map.csv` is `fad33001f7f9591ad14c4c35c1f92649cbd1218907e87472225aa9a9a624fd47` and `input_hour.csv` is `a8f71e922b6b99b8942f373c422283c66c69fb06d71972eaad7f7b0756f3dc22`. The receipt binds 37 buses and 888 hourly rows with 9,678,151.42941892 MWh to the prepared case SHA. Coordinates are explicitly unexported. This is preparation-source coverage, with no operating-state or solution evidence.
