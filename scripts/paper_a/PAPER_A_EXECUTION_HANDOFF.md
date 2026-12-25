# Paper A execution handoff

## Portable read-only integration

On the selected Linux runtime, `julia --startup-file=no --history-file=no --compiled-modules=existing --project=<project-dir> scripts/paper_a/ResearchIntegration.jl inspect-host <descriptor.json> <descriptor-sha256>` checks the resolved descriptor and reports `NO_SOLVE / HOLD`. The trusted launch context must bind the entrypoint and its includes before starting Julia. Use the existing Windows bootstrap and T01 paths for local execution. The public source exchange and the local execution freeze each retain their recorded scope.

The controlled `paper_a.resolved_research_host.v1` descriptor carries:

- `profile`, `hostname`, `uid` and `roots`. Each logical root has `path`, `mount_id`, `device` and `filesystem` from the process's actual mount namespace. Map `01_Input` to controlled native/source and cost bytes, `02_Intermediate` to the qualified prepared case and model references, and `03_Results` to existing attempt and analysis custody. Keep `scratch` separate. Each input/intermediate locator uses the existing artifact reference fields plus `root`. Exactly one `CASE_ROUTE_REFERENCE` locator binds `case_ref_sha256`.
- `rights` contains the exact receipt's `path` and `sha256`. `archive_receipt_sha256` binds the archive rights/readback reference. Inspection checks the rights receipt bytes. Actual consent, entitlement and recoverability depend on their respective evidence.
- `source` binds `commit`, `tree`, `manifest` and `manifest_sha256`. The execution inventory uses schema `paper_a.research_execution_sources.v1` and sorted `files` entries with `path` and `sha256`. `environment` pins the active `project`, effective `lock`, Julia executable and `native_library` with their separate SHA-256 values. The native library check is byte readback. Actual loaded library, ABI, parameters and model identity belong to M4.
- `envelope` uses `paper_a.study_envelope.v1`. The code defines the exact field names and units. Its budget and recovery checks are side-effect-free and require actual authority and guard facts before they can be used at a productive boundary.

For evidence readback, `ResearchIntegration.jl read-evidence <attempt-dir> <pins.json>` verifies the four existing phases using independently supplied `preflight`, `terminal`, `acceptance` and `preservation` SHA-256 pins. The reader returns byte readback status. Feed applicable accepted D24 evidence to the existing replay and comparisons at their recorded scope. An accepted K03 receipt and the matching result index are required for original-result claims. Keep native arrays, original primal evidence and original bound sides distinct.

Start with the exact [Owner decision 56](https://github.com/AlOussama/research-map/blob/ef69279b9112cfac18efb086f5339f1442a1b93c/PAPER_A_TPWRS_COLD_REVIEW_01/CONV_M1/POST_STAGE1_REVIEWS/MA3_SGOV_FINALIZATION_RETURN_20261223/MA3_R_SGOV_MATHEMATICAL_FIRST_20261223/56_SGOV_OWNER_LOCAL_CHECKOUT_REPOSITORY_DATA_EXCHANGE_AND_M1_CLOSURE_20261225.md), the [M0 decision](https://github.com/AlOussama/research-map/blob/c180fb6755d4af4a280cc2aa66a1491efc662f4b/PAPER_A_TPWRS_COLD_REVIEW_01/CONV_M1/POST_STAGE1_REVIEWS/MA3_SGOV_FINALIZATION_RETURN_20261223/MA3_R_SGOV_MATHEMATICAL_FIRST_20261223/REPRO01/M0_SGOV_WORKFLOW_ADOPTION_AND_PARALLEL_DISPATCH.md) and [Research Execution Rules](RESEARCH_EXECUTION_RULES.md). Use M0 §3 for ORCH execution and REPRO §§2–4A for the shared interface. The prepared surface is `NO_SOLVE`. T01 requires a later individual S-GOV decision and the reviewed executable freeze. All local development uses the existing checkout.

## Exact T01 scope

07A/4 R0972, D24 on 23 February 2013, Q70, DCP-C, SERIES_V1, G0, A2, continuous full unscaled edge SOCP. The purpose is a G0-target optimized, original-qualified full portfolio. Conservative improvement over X007-U is secondary. Current inherited evidence is `#001-L = 84223566570.33`, `X007-U = 84657893199.05518`. The candidate result scope is `PORTFOLIO_PRIMAL_RAW_ONLY_NO_NEW_ORIGINAL_L`. Original dual and new Original-L are `BLOCKED`. See the exact [Q6 return](https://github.com/AlOussama/research-map/blob/233e64d90e005d251fdf8e0482dde447d1681d3d/PAPER_A_TPWRS_COLD_REVIEW_01/CONV_M1/FINALIZATION_RETURNS/M2A/T01_Q6_RECHECK_AND_LIVE_PREREQUISITE_CLOSURE.md) and [K03 return](https://github.com/AlOussama/research-map/blob/c3e9d451869d7200cda95a9f66742a2cfb9473b4/PAPER_A_TPWRS_COLD_REVIEW_01/CONV_M1/FINALIZATION_RETURNS/M2A/T01_DECISION_PREREQUISITES_K03_AND_LIVE.md).

## Controlled local basis

| Item | Exact identity |
|---|---|
| FlexPlan.jl base commit | `9339f5888487ce9508a7d1bc4fcdc5eb55a50e05` |
| Tree | `2d7eeb346496af695773412c041337ba0a2d3bf3` |
| Sealed K03 tracked binary diff SHA-256 | `59818284db9b78ee32e16cced81a834b2bbed20909b507712415a1ad1640f31b` |
| Q6 seal SHA-256 | `93cea41049ad2a62f39299a53d60da35d22cd72c4e1afe144097ca341d37b541` |
| Latest K03 seal SHA-256 | `525e641d21f49d36e7e2553415f3b214da47a34a6c24b3896ab6825c87175ade` |
| K03 source manifest SHA-256, 89 entries | `f6e3e8ff34a09eae5b6a3ddcd53a861f561392653249e51fb3c396dc72148482` |
| D02 technical manifest SHA-256 | `03979fb5c57ea3c5fbaa1572e6239927fac6baadbde8664a270527880ef19568` |
| D02 prepared case SHA-256 | `89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3` |
| D02 original cost bridge SHA-256 | `ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5` |
| D02 model profile SHA-256 | `51365907275f9506fab0e65715b7547da7450a58b5c8a36b05a8a34130c5f9f9` |
| D02 native readback receipt SHA-256 | `2189e3b7d4c946bcc16cb51c84c10f2e2f1de49bebc265c78daf6dc903529ec0` |
| Julia 1.11.5 Windows binary SHA-256 | `93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a` |
| Project.toml SHA-256 | `30efd0627fd65a4ef11944e75b669bed0279c1b10ff72f802c66a0da86ceb25e` |
| Manifest-v1.11.toml SHA-256 | `89e4a3323bd8991280d7cac72b9f5fa4941765934201a70fc301b1097d3caa83` |
| Q6 Gurobi 13.0.3 DLL SHA-256 | `8cb168a8766f157f9c5cac11764ec35c6dd68cf7fd9d9b5f830d3b8d2f82a9fc` |

Use the controlled D02 and K03 packages for the case JSON, inputs, cost bridge, converter provenance, native readback, original/native maps and full evidence. The D02 manifest binds the input hashes. The local sealed source also includes the tracked delta and its untracked entrypoints. A plain GitHub checkout at the base commit is insufficient. ORCH supplies authorized access to the controlled packages and the M1 source inventory. The actual converter revision and source-dataset access must be resolved from that custody before portable execution.

## Shared Julia entrypoints

| Operation | Preparation state |
|---|---|
| Bootstrap | `ResearchWorkflow.bootstrap(commit, tree, diff_sha, source_manifest, manifest_sha)` verifies the sealed local base and Julia lock. CLI command `bootstrap` takes these five arguments. |
| Read-only preflight | `ResearchWorkflow.preflight()` and CLI `preflight` observe local facts, validate the candidate time equation and return `HOLD`. CLI `check-admission DECISION CASE INPUTS BRIDGE MONITOR` checks the documented S-GOV decision and explicit Owner consent, then workspace/volume, source inputs, prior #001 receipts and current resources. The command leaves the slot untouched and enables no optimization. |
| Platform planning | CLI `platforms` returns the adopted [M2 planning profile and four exact source pins](research_platforms.json). |
| Manifest and evidence | `artifact_ref`, `write_phase!` and `read_phase` use the shared T01 JSON, hashing and durable atomic writer. CLI `read-phase ATTEMPT PHASE PHASE_SHA` reads a pinned phase and verifies its current artifact references. |
| Registered guarded execution | The v2 invocation uses the existing `Measure-SeriesBPlusRun.ps1 -T01Production` monitor and `run_registered_d24.jl --t01-v2-production DECISION CASE INPUTS BRIDGE MONITOR`. The monitor checks and claims via the v2 modes before starting a guarded child. The child checks the same documented approval, claim and effective attached profile before the single optimizer boundary. The monitor settles actual elapsed time and keeps the existing slot held on ambiguous exit, timing failure or account overrun. The established v1 modes still require the v1 contract. |
| Original replay | Existing `replay_registered_d24.jl` and the bound `k03_result_<Index>` output, scoped separately after terminal. |
| Paper outputs | Consume accepted immutable results through the C1-PAPER claim-to-table/figure lineage. A new accepted T01 result and its manuscript lineage are pending. |

`paper_a.research_run_manifest.v1` has four files in one attempt. Preflight contains identity, authorization, input/model, executable freeze and resource sections. Terminal contains the terminal section and exact preflight SHA-256. Acceptance and preservation each link the exact preflight and terminal SHA-256. Each phase has a separate artifact list with relative path, bytes, SHA-256, role, encoding and rights. Carry full fields and reasons as listed in REPRO §3. Apply custody and admission checks before the writer. Link existing Q6 and K03 payloads at full precision. The phase reader checks predecessor pins and the selected phase's artifact bytes. Read the other phases individually for their artifact readback. The writer is validated on isolated fixtures and awaits production wiring.

## Approval, platforms and data exchange

Decision 58 uses a single ordinary JSON document at `DECISION`. Its `schema` is `paper_a.documented_research_approval.v1`. Its `decision_json` string contains the exact UTF-8 v2 decision with an absolute `decision_file` matching `DECISION`. The `approval` object records `status: APPROVED`, `owner: AlOussama`, `approved_utc`, the exact `attempt_id`, the SHA-256 of the UTF-8 decision string as `decision_sha256`, and the ordinary `sgov_decision` and `owner_consent` evidence references. Both references use the existing `locator` and `sha256` fields.

Each referenced JSON record uses `schema: paper_a.research_approval_evidence.v1`, the same `attempt_id` and `decision_sha256`, and an `actions` object containing the referenced `sgov_decision` or `owner_consent`. A single record can supply both. Each action records `status: APPROVED`, `authority` (`S-GOV` or `AlOussama` respectively), `recorded_utc` and the actual versioned decision or conversation reference as `source_ref`. The Owner action time matches `approved_utc`. The S-GOV action falls from issue time through Owner approval. A correct hash with withdrawn or mismatched content fails admission.

S-GOV and the actual Owner issue the decision through the existing research workflow. ORCH records their authorization. The runner verifies bytes, paths, decision scope and validity under a cooperative research model. These checks do not authenticate the approving person separately from ORCH. A withdrawal at the bound decision path blocks the next pre-entry check. A former PR-review record retains its historical interpretation and is rejected as input to the current v2 route. The current productive route is `HOLD`.

The GitHub decision record carries rights-cleared metadata only. Large or controlled input/output uses authorized Drive or GCS with full inventory and byte/hash readback. The live slot, ledgers, temporary files and outputs use the ordinary on-host filesystem.

The [local T01 resource profile](t01_resource_plan.json) is a prospective decision basis. It keeps the adopted whole-job time equation, explicitly budgets claim-to-guard setup and postterminal K03/archival work, and uses the existing phase floors and Job Object memory limit. The durable terminal manifest points to the exact original/native inventory and monitor receipts. Account settlement extends through durable terminal/log persistence. Evidence still needs separate K03 acceptance and authorized full backup verification.

The local profile remains Windows, Julia 1.11.5 and Gurobi 13.0.3. The separate M2 candidate is GCE Frankfurt 128 GiB, Julia 1.11.5 and Gurobi 14.0.0 with Gurobi.jl 1.10.0. The proposed USD 150 pilot, exact image, lock resolution, resource rights and runtime qualification remain pending. The Gurobi.jl 1.10.0 precompile workload calls the optimizer. The bootstrap path here imports no solver and performs no Pkg install, instantiate or precompile. A future M3 bootstrap must also audit build/startup hooks and disable automatic precompile before any approved setup.

Use the [Colab notebook draft](notebooks/Paper_A_Research.ipynb) on an authorized existing runtime. The notebook expects `PAPER_A_CHECKOUT`, `PAPER_A_JULIA`, `PAPER_A_SOURCE_MANIFEST`, `PAPER_A_SOURCE_MANIFEST_SHA256`, `PAPER_A_WORKFLOW_SHA256`, `PAPER_A_COMMIT`, `PAPER_A_TREE` and `PAPER_A_TRACKED_DIFF_SHA256` from the exact controlled execution handoff. Its code invokes the same Julia CLI. Hosted Colab and the proposed GCE environment await selected-host qualification and its own exact pins. Keep local and remote execution under the same authoritative slot.
