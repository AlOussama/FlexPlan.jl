# Relative data paths: FlexPlan_UC_GSCR

Recorded2026-12-25. All paths below are relative to the named root; no implicit change of current reader/writer paths. This document maps access, not complete backup, scientific acceptance or deletion permission.

## Existing local worktree access

| Worktree role/name | Existing repository-relative data folders | Existing result access |
|---|---|---|
| canonical / FlexPlan_UC_GSCR | WORKTREE_ROOT:`results/` | WORKTREE_ROOT:`_local_results/` (verified existing alias); RESEARCH_RESULTS_ROOT:`FlexPlan_UC_GSCR/` (observed existing data root); LOCAL_D_RESULTS_ROOT:`FlexPlan_UC_GSCR/` (observed existing data root); LOCAL_D_RESULTS_ROOT:`FlexPlan_UC_GSCR_ARCHIVE/` (observed existing data root) |

`RESEARCH_RESULTS_ROOT` is a machine-local externally configured results root. A root-relative locator is not a fabricated checkout-relative path. Cross-volume paths cannot be represented by `..`; use only a verified existing ignored alias or explicit external-root configuration. No new junction or worktree is created.

## Drive-relative native data location

Relative to the owner's Drive root (Meine Ablage / My Drive): `ResearchArchive/FlexPlan_UC_GSCR/`. Project folder was observed present. This relative logical locator is not a share URL or a completeness claim. Read that project's README/state indexes for exact states.

### D: research result archive from 2026-12-25

Relative to My Drive, open `ResearchArchive/FlexPlan_UC_GSCR/NativeData/D_RESEARCHRESULTS_MACRO2_20261225/`. Use `README.md` for the archive scope and `NATIVE_DATA_INDEX.csv` for exact file locations and verification records.

- **Drive mount verification complete for the eligible native scope.** At 21:11 UTC on 2026-12-25, the audit recorded 10,023 verified source states (6,443,350,691 logical bytes) and 2,660 distinct Drive targets (2,576,820,689 bytes), including existing coverage for held items and the two metadata files.
- **Cloud synchronization confirmed by the Drive client.** The refresh on 2026-12-26 at 14:31 UTC confirmed all 2,660 FlexPlan targets with zero pending. Independent server restore remains unverified.

Use indexed entries within their recorded rights and reader scope. Active T01 custody and existing rights, path and runtime holds still apply.

Keep large native data excluded from Git; code and small versionable configuration belong in the matching authorized repository. Do not copy environments, vendored code or non-results pypsa-eur data to Drive. Existing P1 and all ESOM/RAW/source-custody holds remain. Historical results require exact native backup and reader review before local retirement.
