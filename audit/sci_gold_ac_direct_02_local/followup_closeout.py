"""Issue a superseding return after read-only recovery of original chat evidence."""
from pathlib import Path
from fractions import Fraction
import json,csv,hashlib,sys,re,shutil,zipfile,subprocess,ast
O=Path(sys.argv[1]).resolve();P=O.with_name('SCI_GOLD_AC_DIRECT_02_LOCAL_20261127_01');ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR');R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
def H(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def J(p):return json.loads(p.read_bytes())
def W(n,x):(O/n).write_text(json.dumps(x,indent=2,ensure_ascii=False,allow_nan=False),encoding='utf-8')
def rows(p):
    with p.open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def CSV(n,rs):
    fields=list(dict.fromkeys(k for r in rs for k in r))
    with (O/n).open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f,fields);w.writeheader();w.writerows(rs)
assert H(P/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip')=='6d5ac5791876e56740b96185992b22ad3dce21ab2fe524d195a37b08dce4b0ac'
assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()=='a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e'
assert subprocess.run(['git','diff','--quiet'],cwd=ROOT).returncode==0
execution=J(O/'RECOVERED_PROOF_EXECUTION.json');assert len(execution['results'])==3 and all(r['status']=='PASS' for r in execution['results'])
log=(O/'RECOVERED_PROOF_EXECUTION.log').read_text(encoding='utf-8-sig')
assert 'COMMON 638812 deficit 0 boundmismatch 0 0' in log
margins={}
for tag in ['BASE','G2']:
    m=re.search(r'OUTER-IMPLICATION '+tag+r' voltage 8736 thermal 17472 min margins squared (\S+) (\S+) fail (\d+) (\d+) \[\] \[\]',log)
    assert m and int(m[3])==int(m[4])==0 and float(m[1])>0 and float(m[2])>0
    margins[tag]=dict(voltage_planes=8736,thermal_planes=17472,minimum_voltage_squared_reserve=float(m[1]),minimum_thermal_squared_reserve=float(m[2]),failed_voltage_planes=0,failed_thermal_planes=0)
assert 'MATCH exact removed original G2 expressions, keyed by hour/region 6216 67796' in log
transfer=J(O/'recovered_transfer/QCRM/g0_certified_lower_boxdiag_PM0217.json')
assert transfer['G0_lower_EUR_annualized']==127395770699 and transfer['source_terms_checked']==185900 and transfer['constants']==118104
assert transfer['source_SOC_certificate_sha256']==H(P/'reused_soc_stage_retry/SOC/g0_certified_lower_boxdiag_PM0217.json')
for z in execution['input_bindings']:assert H(Path(z['path']))==z['sha256']
shutil.copy2(ROOT/'audit/sci_gold_ac_direct_02_local/followup_chat_evidence.json',O/'FOLLOWUP_CHAT_EVIDENCE.json')
source_manifest=J(O/'ORIGINAL_EVIDENCE_MANIFEST.json');oldindex={str(Path(z['path']).resolve()):z for z in source_manifest['files']}
native_evidence=[]
for tag in ['SOC-WR','QCRM']:
    for name in ['native_psd.json','profile.json']:
        path=R/'DIRECT_GSCR_PM0217_01'/(tag+'_G0')/name;z=J(path);h=H(path)
        assert h==oldindex[str(path.resolve())]['sha256']
        if name=='native_psd.json':assert z['dimensions']==[37]*168 and not any(k in z for k in ['coefficients','A','svec','affine_coefficients'])
        native_evidence.append(dict(path=str(path),sha256=h,bytes=path.stat().st_size,keys=list(z),classification='DIMENSIONS_OR_PROFILE_ONLY_NOT_A_NATIVE_AFFINE_EXPORT'))
W('FOLLOWUP_NATIVE_G0_SEARCH.json',dict(status='UNVERIFIED',finding='No original full native G0 coefficient/svec object recovered. Historical parent and math-reviewer chat show only dimension metadata in the bound G0 directories; writer changes serialize dimensions/case/scaling counts, not coefficient arrays.',objects=native_evidence,search_scope='Original direct-study parent turn 01a21e84-94d8-7bd3-aee3-6cb703fcf663 and original math-reviewer turns; supplied original archive. Existing BASE/current-cone tasks and old PowerModels 0.21.4 exports are not substitutes.',new_export_or_rebuild_performed=False))
W('QCRM_RECOVERED_CERTIFICATE_AUDIT.json',dict(status='PASS',evidence_class='EXACT_ORIGINAL_PROGRAM_RECOVERY_AND_REEXECUTED_BINARY64_RATIONAL_PROJECTION',actual_certificate_targets=['GOLD_PAIR_20261126_01/SOC_BASE_outer/native.mps','GOLD_PAIR_20261126_01/SOC_G2_outer/native.mps'],target_kind='Actual finite supporting-plane LPs from which the archived dual lower certificates were computed',common_primary_coordinates=445795,common_original_rows_including_objective=638812,common_row_deficit=0,bound_mismatches=0,current_eliminations=8736,max_current_determinant_epsilon=1.1186920449417478e-15,outer_implication=margins,removed_G2_rows=6216,removed_G2_coefficients=67796,exact_G0_M_terms_transferred=185900,G0_M_constants=118104,BASE_LB_EUR_floor=126073509961,G2_LB_EUR_floor=128548307287,G0_LB_EUR_floor=127395770699,source_SOC_G0_certificate_sha256=transfer['source_SOC_certificate_sha256'],recovered_proof_hashes=[r['sha256'] for r in execution['results']],review_correction='F02 previously conflated projection into the actually used outer LP with the stronger exact nesting of the finite SOC-QCP. The recovered, pre-existing original proof establishes the former, which is the target of these lower-bound certificates. No stronger finite-QCP nesting is asserted; no new method or tolerance is introduced.',stronger_finite_SOC_QCP_inclusion_status='UNVERIFIED_NOT_USED_AS_CERTIFICATE_PREMISE'))
source_manifest['followup_recovery']=J(O/'FOLLOWUP_RECOVERY_PROVENANCE.json')
source_manifest['followup_input_bindings']=execution['input_bindings']
source_manifest['followup_native_G0_search']=J(O/'FOLLOWUP_NATIVE_G0_SEARCH.json')
pins={r['sha256']:r['path'] for r in source_manifest['followup_recovery']['proof_programs']}
for z in source_manifest['recursive_hash_references']:
    if z['sha256'] in pins:z['matching_files']=[pins[z['sha256']]];z['status']='RECOVERED_ORIGINAL_INLINE_PROGRAM_EXACT_LF_HASH_MATCH'
source_manifest['unresolved_unique_digests']=len({z['sha256'] for z in source_manifest['recursive_hash_references'] if not z['matching_files']})
source_manifest['followup_policy']='Prior 1251-file original-preservation audit retained as historical evidence; this follow-up separately rehashes all recovered-proof inputs and the unchanged prior sealed bundle. It does not relabel the prior audit as a newly rerun 1251-file sweep.'
W('ORIGINAL_EVIDENCE_MANIFEST.json',source_manifest)
model=J(O/'MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json');model['QCRM_actual_certificate_target_projection']=J(O/'QCRM_RECOVERED_CERTIFICATE_AUDIT.json');model['native_G0_search_followup']=J(O/'FOLLOWUP_NATIVE_G0_SEARCH.json')
for c in model['claim_dispositions']:
    if c['claim']=='QCRM_full_original_SOC_projection':c['claim']='QCRM_stronger_finite_SOC_QCP_set_inclusion';c['evidence_class']='STRONGER_CLAIM_NOT_USED_AS_LOWER_CERTIFICATE_PREMISE';c['evidence']='QCRM_RECOVERED_CERTIFICATE_AUDIT.json'
model['claim_dispositions'].append(dict(claim='QCRM_projection_into_actually_used_SOC_outer_LP_and_G0_PSD_transfer',status='PASS',evidence_class='REEXECUTED_ORIGINAL_HASH_PINNED_RATIONAL_PROOF',evidence='QCRM_RECOVERED_CERTIFICATE_AUDIT.json; RECOVERED_PROOF_EXECUTION.log; recovered_transfer/QCRM/g0_certified_lower_boxdiag_PM0217.json'))
W('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',model)
bounds=rows(O/'BOUND_AND_POINT_AUDIT.csv')
for b in bounds:
    if b['claim'] in ['QCRM_BASE_LB','QCRM_G0_LB']:
        b['status']='PASS';b['evidence_class']='REEXECUTED_ORIGINAL_QCRM_SUPPORTING_LP_CERTIFICATE_AND_PSD_TRANSFER';b['evidence']='QCRM_RECOVERED_CERTIFICATE_AUDIT.json; RECOVERED_PROOF_EXECUTION.log; recovered_transfer/QCRM/g0_certified_lower_boxdiag_PM0217.json';b['qualification']='Exact dyadic/rational lower certificate on the actually used outer-LP target, with source/coordinate/objective/bound/plane identity and G0-M transfer verified. No exact finite SOC-QCP nesting claim. Original native G0 transmission remains a separate gate.'
    if b['claim']=='QCRM_DIRECT_PREMIUM':
        b['status']='PASS';b['evidence_class']='INTERVAL_ARITHMETIC_WITH_RECOVERED_ORIGINAL_LOWER_CERTIFICATE';b['qualification']='[0,11109710376] EUR on the original matrix-defined continuous model with tolerance-qualified original witness; full native G0 transmission acceptance remains held. No positive premium, integer optimum or exact AC claim.'
assert max(0,127395770699-137183220337)==0 and 137183220337-126073509961==11109710376
CSV('BOUND_AND_POINT_AUDIT.csv',bounds)
findings=rows(O/'FINDINGS.csv')
for f in findings:
    if f['id']=='F02':
        f['status']='PASS';f['finding']='Closed for the actually used lower-bound certificate targets. Three exact original inline proof programs were recovered from the original math-reviewer chat, matched to all pre-existing LF SHA256s, and reexecuted with zero failed planes/common rows. The original full affine M transfer is independently reexecuted against the freshly recomputed SOC certificate. Prior F02 demanded the stronger finite SOC-QCP nesting in addition to the actual outer-LP projection; that stronger claim is neither established nor used by this certificate.';f['evidence']='FOLLOWUP_RECOVERY_PROVENANCE.json; QCRM_RECOVERED_CERTIFICATE_AUDIT.json; RECOVERED_PROOF_EXECUTION.log; RECOVERED_G0_MATRIX_TRANSFER.log';f['disposition']='CLOSED_SCOPED: QCRM BASE/G0 lower certificates and interval arithmetic admitted for the original matrix-defined binary64 model; no finite-QCP nesting claim, no tolerance extension.'
    elif f['id']=='F01':
        f['finding']+=' Follow-up parent/math-reviewer chat search confirms only dimension metadata in the examined original G0 runs; no native coefficient object recovered.';f['evidence']+='; FOLLOWUP_NATIVE_G0_SEARCH.json; FOLLOWUP_CHAT_EVIDENCE.json'
CSV('FINDINGS.csv',findings)
oldtest=(O/'TEST_LOG').read_text(encoding='utf-8')
test='''FOLLOW-UP / RETURN R2
Prior 101/101 archived regression and 20/20 targeted regression results retained; not rerun because production code is unchanged.
NEW: 3/3 exact original SHA-pinned inline proof programs recovered and reexecuted; all asserted common-row/bound/deletion checks pass, 0 failed voltage/thermal outer planes for BASE and G2.
NEW: original QCRM G0 affine M transfer reexecuted: 185900 terms, 118104 constants, exact original SOC certificate SHA and G0 floor 127395770699 verified.
No Optimize call, weekly solve, original data mutation, production patch, commit or push.
The original proof program prints plane failures rather than asserting their absence; the follow-up closeout independently parses and asserts both failure counts are zero for both targets.
All recovered-program input hashes checked before and after replay; prior sealed bundle hash unchanged.

'''+oldtest
(O/'TEST_LOG').write_text(test,encoding='utf-8')
for p in (ROOT/'audit/sci_gold_ac_direct_02_local').glob('*'):
    if p.is_file():
        if p.suffix=='.py':ast.parse(p.read_bytes(),filename=str(p))
        shutil.copy2(p,O/'review_scripts'/p.name)
names=['ORIGINAL_EVIDENCE_MANIFEST.json','BOUND_AND_POINT_AUDIT.csv','MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json','TEST_LOG','FINDINGS.csv','FOLLOWUP_RECOVERY_PROVENANCE.json','QCRM_RECOVERED_CERTIFICATE_AUDIT.json','FOLLOWUP_NATIVE_G0_SEARCH.json']
table='\n'.join('| `'+n+'` | `'+H(O/n)+'` |' for n in names)
handoff=f'''# DIRECT_GSCR_LOCAL_REVIEW_RETURN — S-GOV — R2

Reviewer **SCI-GOLD-AC-DIRECT-02-LOCAL**. This return supersedes R1 after the owner-requested read-only search of the last local project chat and its original mathematical-reviewer subchat. **Overall disposition: HOLD**, now for the original native G0 transmission gate F01 and exact finite native G0/G3 equivalence F03. **F02 is closed for the actually used QCRM lower-bound certificates.** The immutable R1 bundle remains SHA256 `6d5ac5791876e56740b96185992b22ad3dce21ab2fe524d195a37b08dce4b0ac`; the prior handoff and finding tables are under `prior_return/` for audit history.

Consumer remains `AlOussama/FlexPlan.jl@a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e`, branch `codex/paper-a-q5-digest-139`. Tracked production diff is empty. Case SHA256 `66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b`, parent `ae0f61e54e6aadfc1b4f3cde60f185bbe62c764fde84c96146d714c172b9d531`. Original archive `{R.as_posix()}` is read-only. This follow-up uses a fresh, writable E: result directory and preserves R1. No new optimization, solver study, scientific method, production change, commit, push or worktree.

## Newly recovered original evidence

The original QCRM receipt was made in local project chat **Paper A Wochenlauf korrigieren**, parent `01a2000b-72eb-7ad0-b6fb-794cca143b6b`, by the original math-reviewer subchat `01a2000c-0310-75d3-9dc2-7033a9f6ee73`, turn `01a219c3-fcd8-7720-ba45-6398d92ab06f`, item `exec-cf92e425-4647-42e1-9a0a-c968227a3da6`. Its creation command contains the complete three proof strings. They had been executed inline rather than retained as script files.

Recovery reproduces all three pre-existing LF hashes exactly:

1. `61bf3bb7924c1204741ad1f02a40747e6d7255c1b27acbcc063e95aea028ef0e`
2. `772920eeb051977295baff5409db8152274dff691fa341e85c5705366af1371d`
3. `4bd1b8a6bdacdf56de06728013825cda5dccff0fef07460889c4a945f5b806de`

All three programs were independently reexecuted against the original byte-bound inputs. No solver is imported or called. The result is 638812 matched common original rows including the objective, zero row deficits and zero bound mismatches; 8736 QCRM current eliminations; all 8736 voltage and 17472 thermal supporting planes per BASE/G2 target pass with strictly positive conservative squared reserves; both BASE byte streams reproduce by deleting exactly the original 6216 G2 rows, and all 67796 deleted coefficients match by hour/region. The maximum determinant remainder is `1.1186920449417478e-15`, explicitly absorbed by the existing exact rational supporting-plane proof. No tolerance was widened.

The original G0 transfer program was also reexecuted: all 185900 original affine M terms, including 118104 constants, match under the source coordinate projection. Its freshly recomputed SOC G0 certificate has SHA256 `45f5257139edb5dc33e9766611b7a4c99c1c646b4effe5f91a0c9d1ae15ddcdf` and transfers floor **127395770699 EUR**.

## Correction of F02 and exact scope

R1 treated exact set inclusion into the finite SOC-QCP as an additional necessary premise for the QCRM lower bound. That was too strong for the actual certificate target: the original dual certificate was computed on the exported **SOC supporting-plane LP**, and the recovered original programs prove projection into precisely that LP, with the common original angle/network/objective/domain rows and every used supporting plane checked. The PSD certificate additionally uses the exactly matched original M expressions. This closes the evidence gap for the existing BASE/G0 lower-bound certificates without developing a new method.

**No exact nesting of the full finite SOC-QCP is asserted.** Its status remains UNVERIFIED as a stronger claim; it is not used as a premise of the admitted lower-bound certificate. This is an identification of the actual proved target, not a new relaxation, model alteration or tolerance extension.

## L0–L4 updated dispositions

| Gate | Status | Disposition |
|---|---|---|
| L0 | PASS for bound evidence; historical runtime provenance partly UNVERIFIED | All eight R1 receipts remain identified; R1's unchanged 1251-file preservation record retained. New proof inputs rehashed before/after; recovered original code matches existing hashes; prior bundle unchanged. Full historical Manifest/dirty patches remain F06. |
| L1 | PARTIAL: actual QCRM certificate projection PASS; native G0 UNVERIFIED; exact native equivalence FAIL | Complete prior ordinary-row, angle, cone, physical B/S/M and selector-axis audits retained. QCRM projection into the actually used outer LP and full affine M transfer now reexecuted. Full original 168-block G0 native affine/svec export remains unavailable; rounded native G3 bridges are not exactly the ideal products. |
| L2 | PASS for the matrix-defined binary64 certificates | LPAC/SOC exact dyadic certificate replays retained; QCRM BASE/G0 transfer now verified with recovered original programs. Stronger finite SOC-QCP inclusion is not claimed. |
| L3 | PASS for G0 tolerance-qualified witnesses; LPAC-G3 original GOLD FAIL | Original numerical witness replays retained unchanged; QCRM G2 point passes BASE/G2/G0. No rational-feasibility, exact AC or optimum claims. |
| L4 | Existing regression PASS; P1 source findings retained | R1 101/101 and 20/20 fixture tests retained, not rerun. New three original proof replays and original M transfer pass. Production replay prebinding and transformed Julia audit limitations are compensated in this review, remain unpatched in source. |

## Numerical consequences

KW08/2013, 168 hours, RE70, continuously relaxed commitment; annual-equivalent EUR2025:

| Network | BASE LB / numerical UB | G0 LB / numerical UB | Direct premium arithmetic |
|---|---:|---:|---:|
| LPAC | 125908036326 / 125908201990 | 127407323716 / 128269955797 | [1499121726, 2361919471] |
| SOC-WR | 126073509961 / 126076996187 | 127395770699 / 128111711714 | [1318774512, 2038201753] |
| QCRM | 126073509961 / 137183220337 | 127395770699 / 137183220337 | [0, 11109710376] |

The QCRM lower certificates and interval arithmetic are now qualified on their actual original supporting-LP/matrix targets. The numerical upper witnesses remain tolerance-qualified and are not exactly rational feasible points. Complete native-transmission acceptance remains held. G2−G0 conditional premium arithmetic remains LPAC [80650495, 943390775] and SOC [436595573, 1159229301]. The LPAC-G3 SUBOPTIMAL point remains a separately declared sensitivity, point-minus-BASE [2018025139, 2018190804]; it is not GOLD UB or optimum, and its original Q-KCL and generator-P excess remain disclosed.

## Remaining HOLD points

**F01 remains UNVERIFIED.** The original chat/code history and bound G0 directories contain `native_psd.json` with 168 dimensions of order 37, case identity and scaling/conversion counts; they do not contain full native affine coefficients or svec data. Both source objects were rehashed. No missing original task/export was recovered. A new reconstruction would be new evidence, not the missing historical original; none was performed.

**F03 remains FAIL for exact finite native equivalence.** For the actual native dyad `a=1592262918131443/2251799813685248`, `2*a²=2535301200456458353478625262249/2535301200456458802993406410752 < 1`. The archived native LPAC/SOC and QCRM bridges place this rounded factor differently. The original real-arithmetic equivalence theorem is unchanged; the exact finite coefficient models are not identical. No productive repair or undeclared tolerance is applied. Original G0 matrix eigenvalue checks remain decisive for the accepted numerical witnesses.

F04–F07 retain their scoped dispositions in FINDINGS.csv. In particular, source-level missing pre-evaluation audit hash checks and the transformed Julia angle-audit limitation remain unpatched. Full original MPS replay plus review-side hash binding supply the review evidence. This return closes all points supported by recovered original evidence and leaves unsupported claims explicitly open.

## SHA-bound artifacts

| Artifact | SHA256 |
|---|---|
{table}

`RETURN_ARTIFACT_SHA256.json` binds this sole current handoff and every compact evidence artifact. The ZIP contains all R1 evidence plus the recovered programs, exact receipt-creation command, fresh logs, updated dispositions and input bindings; caches and temporary directories are excluded. R1 remains unchanged. The final ZIP hash is supplied beside the bundle.
'''
(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md').write_text(handoff,encoding='utf-8')
(O/'FINAL_CHECKOUT_STATE.txt').write_text(subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True)+subprocess.check_output(['git','status','--short'],cwd=ROOT,text=True),encoding='utf-8')
excluded={'RETURN_ARTIFACT_SHA256.json','BUNDLE_SHA256.txt','closeout.log','closeout.exit.txt','seal.log','seal.exit.txt'}
files=sorted(p for p in O.rglob('*') if p.is_file() and p.name not in excluded and p.suffix!='.zip' and not any(part in ['julia_depot','tmp','tmp_followup'] for part in p.relative_to(O).parts))
# Preserve the historical prior-return manifest as a bound historical artifact.
prior_manifest=O/'prior_return/RETURN_ARTIFACT_SHA256.json'
if prior_manifest not in files:files.append(prior_manifest);files.sort()
records=[dict(path=p.relative_to(O).as_posix(),bytes=p.stat().st_size,sha256=H(p)) for p in files]
W('RETURN_ARTIFACT_SHA256.json',dict(reviewed_commit='a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e',revision='R2',prior_bundle_sha256=H(P/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip'),handoff_sha256=H(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md'),artifacts=records))
bundle=O/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip'
with zipfile.ZipFile(bundle,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
    for p in [*files,O/'RETURN_ARTIFACT_SHA256.json']:z.write(p,p.relative_to(O).as_posix())
with zipfile.ZipFile(bundle) as z:
    assert z.testzip() is None
    for r in records:
        b=z.read(r['path']);assert len(b)==r['bytes'] and hashlib.sha256(b).hexdigest()==r['sha256'] and H(O/r['path'])==r['sha256']
assert H(P/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip')=='6d5ac5791876e56740b96185992b22ad3dce21ab2fe524d195a37b08dce4b0ac'
digest=H(bundle);(O/'BUNDLE_SHA256.txt').write_text(digest+'  '+bundle.name+'\n',encoding='utf-8')
print(json.dumps(dict(verdict='HOLD: F01 and F03 remain; F02 closed for actual lower certificates',artifacts=len(records),handoff_sha256=H(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md'),bundle_sha256=digest,bundle_bytes=bundle.stat().st_size,prior_bundle_unchanged=True),indent=2))
