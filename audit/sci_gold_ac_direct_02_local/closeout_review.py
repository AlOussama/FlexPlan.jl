"""Build the single evidence-bound scientific return. Never changes original inputs."""
from pathlib import Path
import json,csv,hashlib,sys,subprocess,datetime,math,collections,re,shutil,zipfile
from fractions import Fraction as F
ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR');O=Path(sys.argv[1]);R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
def J(p):return json.loads(Path(p).read_bytes())
def H(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def W(n,z):(O/n).write_text(json.dumps(z,indent=2,ensure_ascii=False,allow_nan=False),encoding='utf-8')
def CSV(n,records):
    fields=list(dict.fromkeys(k for r in records for k in r))
    with (O/n).open('w',encoding='utf-8',newline='') as f:
        out=csv.DictWriter(f,fields);out.writeheader();out.writerows(records)
manifest=J(O/'ORIGINAL_EVIDENCE_MANIFEST.json')
# Rehash all inventoried originals and source files; do not infer preservation
# merely from the write guard or unchanged receipt text.
integrity=[]
for z in manifest['files']:
    p=Path(z['path']);current=H(p) if p.is_file() else None
    if current!=z['sha256'] or not p.is_file() or p.stat().st_size!=z['bytes']:integrity.append(dict(path=str(p),before=z['sha256'],after=current))
W('ORIGINAL_INPUT_PRESERVATION.json',dict(status='PASS' if not integrity else 'FAIL',checked_files=len(manifest['files']),changed=integrity))
print('ORIGINAL INTEGRITY',len(manifest['files']),len(integrity),flush=True)
external=[]
rawroot=Path('D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv')
for p in [rawroot/x for x in ['generators.csv','generators-p_max_pu.csv','snapshots.csv','links.csv']]+[R.parent/'TECH_FULL37_FIVE_WEEKS_RE50_20261115_01/AP1_EXPORT/week_8/case_manifest.json',R.parent/'PAPER_A_BUNDLE_20261123_GOLD01/02_final_rows/WK08-70-G2-LP.json']:
    external.append(dict(path=str(p),bytes=p.stat().st_size if p.is_file() else None,sha256=H(p) if p.is_file() else None,status='ACCESSIBLE_AND_HASHED' if p.is_file() else 'NOT_ACCESSIBLE'))
manifest['external_replay_inputs']=external
manifest['per_model_inputs']={}
for tag in ['LPAC','SOC-WR','QCRM']:
    base=R/('QCRM_GOLD_PAIR_01/BASE' if tag=='QCRM' else 'BASE_PAIR_20261126/'+tag)
    g2=R/'CONFIRMED_QBOX'/(tag+'_native');g3=R/'DIRECT_GSCR_PM0217_01'/(tag+'_G3')
    manifest['per_model_inputs'][tag]=dict(BASE=str(base),G2=str(g2),G0=dict(ordinary_original=str(base/'native.mps'),matrix_definition=str(g3/'audit_terms.csv'),original_168_PSD_native_coefficient_export='NOT_ACCESSIBLE: no G0 task/CBF or unscaled JuMP-to-native coefficient export in inventoried archive'),G3=str(g3),role_files={method:[str(folder/name) for name in ['native.mps','export.json','profile.json','native_columns.csv','audit_terms.csv','terminal_coordinates.csv','removed_g2_rows.csv'] if (folder/name).is_file()] for method,folder in [('BASE',base),('G2',g2),('G3',g3)]})
for z in manifest['recursive_hash_references']:
    if not z['matching_files']:z['status']='UNRESOLVED_DIGEST: may be logical identity, aggregate hash, normalized source or inaccessible object; not a fabricated missing-file determination'
manifest['unresolved_unique_digests']=len({z['sha256'] for z in manifest['recursive_hash_references'] if not z['matching_files']})
manifest['original_preservation_report_sha256']=H(O/'ORIGINAL_INPUT_PRESERVATION.json')
manifest['context_chat']=dict(thread_id='01a2000b-72eb-7ad0-b6fb-794cca143b6b',title='Paper A Wochenlauf korrigieren',use='Runtime/depot paths and sensitivity approval context only; never substitutes for original evidence')
manifest['runtime_review']=dict(julia='1.11.5',manifest_v1_11_sha256=H(ROOT/'Manifest-v1.11.toml'),PowerModels='0.21.7 (pinned manifest; full regression)',Gurobi='13.0.3 per original export and licensed regression',historical_python='C:/ProgramData/anaconda3/python.exe; NumPy 2.3.5; SciPy 1.17.0',alternate_python='E:/Programme/PowerMCP/.venv/Scripts/python.exe; NumPy 2.4.6; SciPy 1.18.1',historical_dirty_delta='UNVERIFIED: per-run full dirty patch and archived runtime Manifest were not supplied as bound objects; runtime source hashes retained in original profiles',excluded='DIRECT_GSCR_20261127_01 older PowerModels 0.21.4 direct export')
W('ORIGINAL_EVIDENCE_MANIFEST.json',manifest)
physical=J(O/'PHYSICAL_MATRIX_RECONSTRUCTION.json')
physical_ok=len(physical)==3 and all(z['status']=='PASS' for z in physical.values())
assert physical_ok, 'Full physical reconstruction must be dispositioned before finalizing this return'
physical_case=J(O/'PHYSICAL_CASE_AUDIT.json')
physical_case['full_B_S_M_physical_reconstruction_status']='PASS'
physical_case['limitation']='Original selective/PHS strength coordinates were recovered uniquely from prescribed original native rows in the follow-up audit. Physical B/S/M coefficient reconstruction is complete; the original G0 native PSD transmission remains unavailable.'
physical_case['followup_evidence']='PHYSICAL_MATRIX_RECONSTRUCTION.json and PHYSICAL_B_S_M_*.npz'
W('PHYSICAL_CASE_AUDIT.json',physical_case)
native=J(O/'MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json');native['negative_controls']=J(O/'NEGATIVE_CONTROL_RESULTS.json');native['physical_case']=physical_case
native['independent_physical_B_S_M']={tag:{k:v for k,v in z.items() if k not in ['selector_ledger','hourly_minimum_eigenvalues']} for tag,z in physical.items()}
for tag,sub in [('LPAC','reused_strength/LPAC'),('SOC-WR','reused_strength/SOC'),('QCRM','reused_qcrm_strength/QCRM')]:
    native.setdefault('full_G3_original_replay',{})[tag]={name:J(O/sub/name) for name in ['physical_G0_to_native_G3_strength.json','physical_G0_to_native_G3_network.json']}
a=F(float('7.0710678118654746e-01'));fac=2*a*a
native['finite_native_equivalence']=dict(status='FAIL',evidence_class='EXACT_DYADIC_COEFFICIENT_SUBSTITUTION',a=str(a),two_a_squared=str(fac),one_minus_two_a_squared=str(1-fac),delta_float=float(1-fac),LPAC_and_SOC='Native q1*q2 >= (2*a^2)*Mij^2, slightly weaker than ideal',QCRM='Native (2*a^2)*q1*q2 >= Mij^2, slightly stronger than ideal',qualification='Real-arithmetic G0/G3 theorem is not reopened. Finite native equivalence must be classified separately; independent G0 eigenvalue replay remains decisive for numerical witnesses.')
native['full_168_PSD_native_affine_readback']=dict(status='UNVERIFIED',reason='Original G0 native coefficient export not accessible; small Clarabel svec regression is a fixture only.')
W('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',native)
audit=[]
def add(claim,status,cls,value=None,expected=None,evidence='',qualification=''):
    audit.append(dict(claim=claim,status=status,evidence_class=cls,value_EUR=value,expected_EUR=expected,evidence=evidence,qualification=qualification))
lowpaths={'LPAC_BASE':'LPAC_BASE_outer/LPAC_BASE_outer_dual','SOC_BASE':'SOC_BASE_outer/SOC_BASE_outer','LPAC_G2':'LPAC_G2_outer/LPAC_G2_outer','SOC_G2':'SOC_G2_outer/SOC_G2_outer'}
L={};U={}
expectedL={'LPAC_BASE':125908036326,'SOC_BASE':126073509961,'LPAC_G2':128350606292,'SOC_G2':128548307287,'LPAC_G0':127407323716,'SOC_G0':127395770699}
for key,p in lowpaths.items():
    path=O/'reused_lower_original_runtime'/p;z=J(path);v=z['exact_bound_EUR_floor'];exact=F(int(z['exact_bound_numerator']),int(z['exact_bound_denominator']));assert math.floor(exact)==v;L[key]=v
    add(key+'_LB','PASS' if v==expectedL[key] else 'FAIL','REEXECUTED_EXACT_DYADIC_LAGRANGE_AND_OUTER_ROW_AUDIT',v,expectedL[key],str(path.relative_to(O)),'All sign projections, exact residual support, objective offset and divisor 2^20 recomputed; outer support-plane checks reexecuted separately.')
for key,p,field,num,den in [('LPAC_G0','reused_lower_original_runtime/LPAC_G0/exact_dual_1.json','lower_original_EUR2025_annual_floor','bound_numerator','bound_denominator'),('SOC_G0','reused_soc_stage_retry/SOC/g0_certified_lower_boxdiag_PM0217.json','original_cost_EUR_annual_equivalent_lower_floor','exact_numerator','exact_denominator')]:
    z=J(O/p);v=z[field];assert math.floor(F(int(z[num]),int(z[den])))==v;L[key]=v
    add(key+'_LB','PASS' if v==expectedL[key] else 'FAIL','REEXECUTED_EXACT_PSD_DUAL_AND_BOX_SUPPORT',v,expectedL[key],p,'Certificate applies to original binary64 affine matrix definition; full independent physical/native G0 identity remains a separate L1 gate.')
for key,v in [('QCRM_BASE',126073509961),('QCRM_G0',127395770699)]:
    L[key]=v;add(key+'_LB','UNVERIFIED','UNQUALIFIED_SOC_TRANSFER',v,v,'QCRM_GOLD_PAIR_01/independent_qcrm_from_soc_outer.json; G0_EIGEN_CUTS_20261127_01/QCRM/g0_certified_lower_boxdiag_PM0217.json','Receipt is identified. Full required projection into the actual finite SOC-WR model including all angle/current/voltage/thermal constraints is not established here. No accepted QCRM LB claimed.')
expectedU={'LPAC_BASE':125908201990,'SOC_BASE':126076996187,'LPAC_G2':128350714491,'SOC_G2':128555000000,'LPAC_G0':128269955797,'SOC_G0':128111711714,'QCRM_G0':137183220337,'QCRM_BASE':137183220337,'QCRM_G2':137183220337}
for key in expectedU:
    p=O/'reused_points'/key/'independent_original_dyadic.json';z=J(p);v=z['primal_upper_numerical_ceil_EUR'];U[key]=v
    add(key+'_UB','PASS' if z['qualified'] and v==expectedU[key] else 'FAIL','TOLERANCE_QUALIFIED_ORIGINAL_FULL_MPS_WITNESS',v,expectedU[key],str(p.relative_to(O)),'All original rows, domains, chronology and strict energy checked. G0 eigenvalues numerically checked. This is not an exactly rational feasible UB or an exact AC point.')
premiums={}
for tag in ['LPAC','SOC','QCRM']:
    pair=[max(0,L[tag+'_G0']-U[tag+'_BASE']),U[tag+'_G0']-L[tag+'_BASE']];premiums[tag]=pair
    add(tag+'_DIRECT_PREMIUM','UNVERIFIED' if tag=='QCRM' else 'PASS','CONDITIONAL_INTERVAL_ARITHMETIC',str(pair),str({'LPAC':[1499121726,2361919471],'SOC':[1318774512,2038201753],'QCRM':[0,11109710376]}[tag]),'recomputed from bound/point rows','Arithmetic PASS does not close the outstanding physical/native model-identity gate. QCRM interval is unqualified because its transferred BASE/G0 LB is unqualified.')
for tag in ['LPAC','SOC']:
    pair=[max(0,L[tag+'_G2']-U[tag+'_G0']),U[tag+'_G2']-L[tag+'_G0']];premiums[tag+'_G2_minus_G0']=pair
    add(tag+'_G2_MINUS_G0','PASS','CONDITIONAL_INTERVAL_ARITHMETIC',str(pair),str({'LPAC':[80650495,943390775],'SOC':[436595573,1159229301]}[tag]),'exact ordinary model identities + original numerical witnesses','Conditioned on the stated matrix definitions and numerical-witness qualification, not integer or exact AC optimality.')
g3=J(O/'reused_g3point/baseline/original_gscr_replay.json');phys=g3['physical']['largest_violations'];matrix=g3['original_matrix'];j=F(float(g3['original_cost_EUR2025']));sensitivity=[math.floor(j-U['LPAC_BASE']),math.ceil(j-L['LPAC_BASE'])]
add('LPAC_G3_GOLD_UB','FAIL','ORIGINAL_MPS_AND_PHYSICAL_REPLAY',g3['original_cost_EUR2025'],None,'reused_g3point/baseline/original_gscr_replay.json','SUBOPTIMAL. Native '+str(matrix['max_any_constraint_violation'])+'; P-KCL '+str(phys['P_KCL_MW']['value'])+' MW; Q-KCL '+str(phys['Q_KCL_MVAr']['value'])+' MVAr; generator P excess '+str(phys['gen_MW']['value'])+' MW. Fails original GOLD; never admitted as GOLD UB or optimum.')
add('LPAC_G3_SENSITIVITY_DECLARED_TWO_GATES','PASS','SEPARATELY_DECLARED_POINT_SENSITIVITY',str(sensitivity),'[2018025139, 2018190804]','reused_g3point/baseline/original_gscr_replay.json','Only native <=2.5e-5 and P-KCL <=.0025 MW are separately approved; no implied widening of Q-KCL or generator-P gates. Point minus BASE interval, not an optimum gap.')
add('LPAC_G3_SENSITIVITY_FULL_ORIGINAL_GATES','FAIL','ORIGINAL_GATES_UNCHANGED',None,None,'same original replay','Q-KCL .0004251 > .0001 MVAr and generator-P .0011556 MW remain disclosed. Two-gate sensitivity is not full physical feasibility qualification.')
CSV('BOUND_AND_POINT_AUDIT.csv',audit)
findings=[
 dict(id='F01',priority='P0',gate='L1',status='UNVERIFIED',claim='Complete native G0 transmission identity',finding='No archived 168-block G0 native affine-coefficient/svec export. Independent physical B/S/M reconstruction is complete after unique recovery of 11760 selector axes per network; that and complete native G3 blocks do not substitute for the missing native G0 transmission gate.',evidence='MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json; PHYSICAL_MATRIX_RECONSTRUCTION.json',disposition='S-GOV HOLD for full requested original-evidence acceptance; obtain bound G0 native coefficient provenance without changing protected originals.'),
 dict(id='F02',priority='P0',gate='L1/L2',status='UNVERIFIED',claim='QCRM lower-bound transfer',finding='Archived receipt proves/claims transfer to a finite supporting-plane LP and explicitly does not establish nesting in the actual finite SOC-QCP. The handoff requires that stronger full projection or an unqualified bound. Both QCRM transferred LBs and its scientific premium upper endpoint remain unqualified.',evidence='ORIGINAL_EVIDENCE_MANIFEST.json; BOUND_AND_POINT_AUDIT.csv',disposition='Do not accept transferred QCRM LB/premium until required original-model projection evidence is supplied.'),
 dict(id='F03',priority='P0',gate='L1',status='FAIL',claim='Exact native G0/G3 equivalence',finding='Actual binary64 SOC bridge has 2*a^2<1. LPAC/SOC native constraints are slightly weaker, QCRM native bridge slightly stronger than the ideal exact product. Native coefficient identity must not be conflated with the established real-arithmetic theorem.',evidence='MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json finite_native_equivalence; reused_qcrm_strength/QA_ONLY_PATCH.diff',disposition='Separate finite-precision classification; retain independent G0 eigenvalue qualification; no production patch in this review.'),
 dict(id='F04',priority='P1',gate='L4',status='FAIL',claim='Production replay pre-evaluation hash binding',finding='Controlled read substitution of actual audit bytes changes a matrix constant. Production replay completes and writes a new report; it has no expected pre-evaluation audit_terms/terminal_coordinates hash check. Review-side missing/duplicate key and hash guards reject negative controls.',evidence='reused_g3point/baseline/original_gscr_replay.json; reused_g3point/tampered_terms_negative_control/original_gscr_replay.json; NEGATIVE_CONTROL_RESULTS.json',disposition='Future scoped repair can bind input ledgers before evaluation. Current return binds original files independently.'),
 dict(id='F05',priority='P1',gate='L4',status='FAIL',claim='Julia audit after in-place scaling as original replay',finding='A violated original angle row is hidden by the transformed primal_feasibility_report after multiplication by 2^-26. Negative control passes as an expected detection of this limitation. Full original MPS replay remains necessary.',evidence='targeted_regression_retry.log; scripts/paper_a/week_ac_audit.jl at reviewed commit',disposition='Do not use transformed Julia audit alone as original-model qualification.'),
 dict(id='F06',priority='P1',gate='L0/L2',status='UNVERIFIED',claim='Historical runtime/dirty reproducibility',finding='Per-run bound historical Manifest and full dirty patches are absent. Historical Anaconda NumPy 2.3.5 reproduces LPAC 127407323716; NumPy 2.4.6 computes 127407324917 using the same inspected algorithm. Version-dependent inference ordering is a candidate cause, not separately isolated.',evidence='ORIGINAL_EVIDENCE_MANIFEST.json runtime_review; lower_original_runtime.log; lower_replay.log',disposition='Preserve exact historical runtime binding and exact rational output; alternate result does not falsify the smaller historical lower bound.'),
 dict(id='F07',priority='P1',gate='L3',status='FAIL',claim='LPAC-G3 admission at original GOLD gates',finding='Original P/Q-KCL and native limits are exceeded. Declared native/P sensitivity criteria pass; Q-KCL and generator-P excess are separately recorded and cannot inherit an undeclared tolerance extension.',evidence='BOUND_AND_POINT_AUDIT.csv',disposition='Sensitivity point only; no GOLD UB, exact feasibility or optimum claim.')]
CSV('FINDINGS.csv',findings)
logs=sorted(p for p in O.glob('*.log') if p.name!='closeout.log')
testtext=['SCI-GOLD-AC-DIRECT-02-LOCAL — TEST_LOG','Reviewed commit a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e','Archived regression: 101/101 PASS; new run julia_regression.log exit 0.','Targeted final regression: DCP 6/6, native G0 svec 4/4, native G3 7/7, original-angle negative control 3/3; total 20/20.','Python syntax: every current scripts/paper_a/*.py parsed with ast.parse; PYTHON_SYNTAX_CHECK.json.','No general optimization: only explicitly authorized small regression solves. Original weekly points/duals read only.','Reused verifier JSON retains original author labels: those labels describe the archived program, not a new independent reviewer. The wrapper, native cross-checks and input hashes identify this review.','Initial QA import/output-directory/readback assumptions were corrected in review-only code; failed attempts and successful retries retained. No production changes.','A wrapper exit 0 is NOT sufficient: per-task ERROR.json and semantic report statuses were inspected. QCRM unsupported initial bridge assumption was resolved by the documented QA-only patch.','Small native G0 test uses Clarabel, not the absent original 168-hour MOSEK transmission.','Logs:']
testtext.extend(f'{p.name} SHA256 {H(p)}' for p in logs)
(O/'TEST_LOG').write_text('\n'.join(testtext)+'\n',encoding='utf-8')
bindings={n:H(O/n) for n in ['ORIGINAL_EVIDENCE_MANIFEST.json','BOUND_AND_POINT_AUDIT.csv','MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json','TEST_LOG','FINDINGS.csv','PHYSICAL_CASE_AUDIT.json','PHYSICAL_MATRIX_RECONSTRUCTION.json','NEGATIVE_CONTROL_RESULTS.json','ORIGINAL_INPUT_PRESERVATION.json']}
bindingtable='\n'.join(f'| `{n}` | `{h}` |' for n,h in bindings.items())
text=f'''# DIRECT_GSCR_LOCAL_REVIEW_RETURN — S-GOV

Reviewer: **SCI-GOLD-AC-DIRECT-02-LOCAL**, independent from original solver/writer. Review complete as a disposition of every L0–L4 requirement; **scientific acceptance: HOLD / NOT ACCEPTED** because F01–F03 remain central. An UNVERIFIED is not a false PASS and is not a demonstrated incorrect numerical bound.

Reviewed consumer: `AlOussama/FlexPlan.jl@a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e`, branch `codex/paper-a-q5-digest-139`. No tracked production changes, merge, new worktree, general weekly optimization, or reopening of established mathematical theory. Specification gate: SPECIFICATION_READY for review. Reuse: archived exact arithmetic/evaluators plus separate original-record, key, physical-stamp and native-backend cross-checks. QA-only QCRM reader adaptation is preserved as a source diff; no production patch.

Case SHA256 `66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b`; parent `ae0f61e54e6aadfc1b4f3cde60f185bbe62c764fde84c96146d714c172b9d531`. Original archive `{R.as_posix()}`. New outputs are exclusively in this separate E: directory. Initial E: free space 47,922,900,992 bytes; write probe passed.

## Gate dispositions

| Gate | Status | Original evidence and practical limit |
|---|---|---|
| L0 | PASS for eight receipts and accessible inventoried bytes; UNVERIFIED for complete historical runtime provenance | All eight SHA256/byte counts match; {len(manifest['files'])} original/source files independently hashed and rehashed unchanged. Recursive digest register and per-network BASE/G2/G0/G3 role manifest supplied. Unresolved logical/aggregate digests are distinguished from specifically NOT_ACCESSIBLE G0 native exports. Old 0.21.4 direct exports excluded. |
| L1 | UNVERIFIED / exact-native equivalence FAIL | All BASE/G2 retained original records match exactly after 6216 strength-row deletions per network. All three G3 ordinary models match BASE after allocation/bridge deletion; all 8736 edges, 6216 nodes and bridge coefficients rebound to original M ledgers, including isolated nodes. All 118104 M keys per network complete and unique. Physical B/S/M independently reconstructed for all hours, with all variable coefficients exactly matched after unique recovery of 11760 selector axes per network. Full 168-block native PSD coefficient provenance remains unverified. QCRM projection not qualified. |
| L2 | PASS scoped binary64 LPAC/SOC certificate arithmetic; QCRM UNVERIFIED | Four BASE/G2 ordinary exact dual certificates, LPAC PSD dual and fresh SOC strength-free Stage-A/PSD correction reexecuted. All external support planes checked against affine/quadratic originals; no Optimize call. The requested LPAC/SOC floors reproduce in the historical runtime. QCRM receipts identified, transferred LBs unqualified at the stronger requested L1 gate. |
| L3 | PASS for listed numerical original-model witnesses; LPAC-G3 GOLD FAIL | Full original MPS rows, domains, cost, chronology, strict quota and physical P/Q metrics reexecuted. All direct G0 witness ceilings reproduce. QCRM witness independently passes unmodified BASE, G2 and matrix G0 tests. Numerical witnesses are not exactly rational feasible UBs and not exact AC solutions. |
| L4 | Regression PASS; provenance/negative-control findings FAIL | New 101/101 archived regression and 20/20 targeted checks pass; Python syntax passes. Production G3 audit-term tampering and transformed Julia angle-audit limitations demonstrated. Review-side missing/duplicate/hash controls reject malformed inputs. These fixture tests do not prove the large original models. |

## Recomputed bounds and permitted claims

Annual-equivalent EUR2025 for KW08/2013, 168 hours, RE70, continuously relaxed commitment:

| Network | BASE LB / numerical UB | G0 LB / numerical UB | Direct premium arithmetic |
|---|---:|---:|---:|
| LPAC | 125908036326 / 125908201990 | 127407323716 / 128269955797 | [1499121726, 2361919471] |
| SOC-WR | 126073509961 / 126076996187 | 127395770699 / 128111711714 | [1318774512, 2038201753] |
| QCRM | 126073509961 **unqualified transfer** / 137183220337 | 127395770699 **unqualified transfer** / 137183220337 | [0, 11109710376] **unqualified interval** |

LPAC/SOC interval arithmetic is correct for the identified numerical-model certificates and witnesses; complete scientific acceptance is withheld at L1. G2 LB/UB reproduce as LPAC 128350606292/128350714491 and SOC 128548307287/128555000000. On the verified ordinary-model identity, the conditional G2−G0 arithmetic is LPAC [80650495, 943390775], SOC [436595573, 1159229301]. No integer-optimum or exact-AC claims.

Exact rational numerators, denominators, projected signs, residual box supports and currency floors are in the reexecuted certificate JSONs. For SOC the fresh strength-free domain derivation is `reused_soc_stage_retry/SOC/g0_dual_stage_a.json`; PSD/affine corrections and exact final fraction are in the sibling certificate. The original divisor 2^20 and MPS objective offset are handled once. LPAC dyadic PSD multipliers are evaluated as true quadratic forms, independently of rounded search rows. No finite LB is admitted with unbounded residual support.

The LPAC-G3 SUBOPTIMAL point has J={g3['original_cost_EUR2025']:.5f} EUR, native violation {matrix['max_any_constraint_violation']:.10g}, P-KCL {phys['P_KCL_MW']['value']:.10g} MW, Q-KCL {phys['Q_KCL_MVAr']['value']:.10g} MVAr, generator-P excess {phys['gen_MW']['value']:.10g} MW. It fails original GOLD. Its separately declared native/P sensitivity limits pass; Q and generator-P excess remain unqualified at their original limits. Point-minus-BASE arithmetic yields {sensitivity}; it is not an optimum or GOLD UB. Full physical extrema and all hourly eigenvalues are retained in the replay JSON.

## Model and evidence limits

Online Q/P=.4, load pf=.98, 43 HVDC links, new renewable Q based on invested MW even at zero availability, and absence of terminal MVA circles are scenario-model assumptions. Full branch/current/thermal row counts and QCRM nonnegative current factors are checked. Passive B0 and every constant M entry are independently reconstructed from physical primitives. Native source normalization matches exactly. For every network all 8400 selective-SYN and 3360 PHS selector axes are uniquely recovered from the prescribed original count/online rows, then physical source strength and available-renewable exposure are reconstructed from case parameters and original profiles. Every variable coefficient matches the original M ledger exactly; complete hourly B/S/M arrays, eigenvalues, selector-row evidence and numerical physical-stamp differences are supplied. This uses no M-r identity. GFM reclassification is treated as point construction: the final vector is replayed against unchanged original rows, never used as a model change. Inner LPs provide search points only, never LBs.

For exact native G3 coefficients a={a}, 2a²={fac}<1. LPAC/SOC and QCRM use different placements of the rounded rotation. The ideal real-arithmetic equivalence is preserved as prior theory; exact equality of the finite native algebraic feasible sets fails this coefficient check. The small Clarabel fixture verifies actual native svec coefficients including sqrt(2); it is not the missing full original MOSEK coefficient replay.

The bound/point CSV supplies PASS/FAIL/UNVERIFIED and evidence class per claim; FINDINGS.csv supplies P0/P1 dispositions. S-GOV may retain independently reproduced numerical evidence, but should not release the full original-evidence scientific closeout until F01–F03 have a supported disposition. No new optimization is requested by this return.

## SHA-bound return artifacts

| Artifact | SHA256 |
|---|---|
{bindingtable}

`RETURN_ARTIFACT_SHA256.json` binds this handoff and all compact QA evidence. The single ZIP bundle excludes E: Julia caches and includes exact review scripts, failed attempts, successful retries, input manifest and all claim dispositions. Its SHA256 is supplied beside the ZIP and in the delivery message. Historical original files remain in place and unchanged.
'''
(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md').write_text(text,encoding='utf-8')
# Include all review source in the single return; no executable relies on an
# untracked source file that is absent from the bundle.
support=O/'review_scripts';support.mkdir(exist_ok=True)
for p in (ROOT/'audit/sci_gold_ac_direct_02_local').glob('*'):
    if p.is_file():shutil.copy2(p,support/p.name)
state=subprocess.check_output(['git','status','--short'],cwd=ROOT,text=True)
(O/'FINAL_CHECKOUT_STATE.txt').write_text(subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True)+state,encoding='utf-8')
skip={'julia_depot','tmp'}
files=[p for p in O.rglob('*') if p.is_file() and not any(part in skip for part in p.relative_to(O).parts) and p.name not in ['RETURN_ARTIFACT_SHA256.json','BUNDLE_SHA256.txt','closeout.log','closeout.exit.txt'] and p.suffix!='.zip']
payload=[dict(path=p.relative_to(O).as_posix(),bytes=p.stat().st_size,sha256=H(p)) for p in sorted(files)]
W('RETURN_ARTIFACT_SHA256.json',dict(reviewed_commit='a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e',handoff_sha256=H(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md'),artifacts=payload))
bundle=O/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip'
with zipfile.ZipFile(bundle,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
    for p in [*sorted(files),O/'RETURN_ARTIFACT_SHA256.json']:z.write(p,p.relative_to(O).as_posix())
with zipfile.ZipFile(bundle) as z:assert z.testzip() is None
digest=H(bundle);(O/'BUNDLE_SHA256.txt').write_text(digest+'  '+bundle.name+'\n',encoding='utf-8')
print(json.dumps(dict(verdict='HOLD / NOT ACCEPTED',handoff_sha256=H(O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md'),bundle=str(bundle),bundle_bytes=bundle.stat().st_size,bundle_sha256=digest),indent=2),flush=True)
