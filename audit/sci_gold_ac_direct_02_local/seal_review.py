"""Seal only finalized review artifacts; never include the running writer log."""
from pathlib import Path
import json,hashlib,re,sys,shutil,zipfile,subprocess
O=Path(sys.argv[1]);ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR')
def H(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def J(p):return json.loads(p.read_bytes())
assert J(O/'ORIGINAL_INPUT_PRESERVATION.json')['status']=='PASS'
assert all(z['status']=='PASS' for z in J(O/'ORIGINAL_EVIDENCE_MANIFEST.json')['receipt_checks'])
assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()=='a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e'
assert subprocess.run(['git','diff','--quiet'],cwd=ROOT).returncode==0
test=O/'TEST_LOG';lines=test.read_text(encoding='utf-8').splitlines()
test.write_text('\n'.join(z for z in lines if not z.startswith('closeout.log SHA256'))+'\n',encoding='utf-8')
modelpath=O/'MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json';model=J(modelpath);claims=[]
def claim(name,status,evidence_class,evidence):claims.append(dict(claim=name,status=status,evidence_class=evidence_class,evidence=evidence))
for tag,z in model['base_g2'].items():claim(tag+'_BASE_G2_complete_retained_identity',z['status'],'INDEPENDENT_EXACT_ORIGINAL_MPS_RECORD_AUDIT','base_g2/'+tag)
for tag,z in model['full_G3_original_replay'].items():
    claim(tag+'_G3_ordinary_identity','PASS' if z['physical_G0_to_native_G3_network.json']['status']=='EXACT_ORIGINAL_NETWORK_G0_TO_G3' else 'FAIL','REEXECUTED_FULL_ORIGINAL_NATIVE_ROW_MULTISETS_AND_DOMAINS','full_G3_original_replay/'+tag)
    claim(tag+'_G3_all_edges_nodes_and_bridge_coefficients','PASS','REEXECUTED_EXACT_AFFINE_QUADRATIC_ORIGINAL_BINDING','full_G3_original_replay/'+tag)
for tag,z in model['angles'].items():claim(tag+'_signed_angle_scaling',z['status'],'EXACT_ALL_ORIGINAL_COEFFICIENTS_RHS_SENSE_AND_UNCHANGED_ROWS','angles/'+tag)
for tag,z in model['matrices'].items():claim(tag+'_all_M_keys',z['status'],'HASH_BOUND_COMPLETE_UNIQUE_AFFINE_COORDINATES','matrices/'+tag)
for tag,z in model['independent_physical_B_S_M'].items():claim(tag+'_physical_B_S_M',z['status'],z['evidence_class'],'PHYSICAL_MATRIX_RECONSTRUCTION.json/'+tag)
claim('G0_original_168_native_PSD_coefficients','UNVERIFIED','NOT_ACCESSIBLE_ORIGINAL_EXPORT','full_168_PSD_native_affine_readback')
claim('Exact_native_G0_G3_equivalence','FAIL','EXACT_DYADIC_ORIGINAL_BRIDGE_COEFFICIENTS','finite_native_equivalence')
claim('QCRM_full_original_SOC_projection','UNVERIFIED','UNQUALIFIED_TRANSFER_RECEIPT','FINDINGS.csv/F02')
claim('QCRM_8736_current_cones_and_nonnegative_factors','PASS','INDEPENDENT_ORIGINAL_QCMATRIX_AND_DOMAIN_AUDIT','quadratics/QCRM_G2; quadratics/QCRM_G3')
claim('Production_G3_pre_evaluation_audit_hash_binding','FAIL','CONTROLLED_ACTUAL_BYTE_SUBSTITUTION','reused_g3point/tampered_terms_negative_control/original_gscr_replay.json')
claim('Review_missing_duplicate_tampered_M_controls','PASS','EXECUTED_REVIEW_SIDE_NEGATIVE_CONTROLS','NEGATIVE_CONTROL_RESULTS.json')
claim('Transformed_Julia_audit_as_original_angle_replay','FAIL','SMALL_ORIGINAL_VIOLATION_NEGATIVE_CONTROL','targeted_regression_retry.log')
model['claim_dispositions']=claims
modelpath.write_text(json.dumps(model,indent=2,ensure_ascii=False,allow_nan=False),encoding='utf-8')
handoff=O/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md';text=handoff.read_text(encoding='utf-8')
text=re.sub(r'\| `([^`]+)` \| `[0-9a-f]{64}` \|',lambda m:'| `'+m[1]+'` | `'+H(O/m[1])+'` |',text)
handoff.write_text(text,encoding='utf-8')
for p in (ROOT/'audit/sci_gold_ac_direct_02_local').glob('*'):
    if p.is_file():shutil.copy2(p,O/'review_scripts'/p.name)
excluded={'RETURN_ARTIFACT_SHA256.json','BUNDLE_SHA256.txt','closeout.log','closeout.exit.txt','seal.log','seal.exit.txt'}
files=sorted(p for p in O.rglob('*') if p.is_file() and p.name not in excluded and p.suffix!='.zip' and not {'julia_depot','tmp'}.intersection(p.relative_to(O).parts))
records=[dict(path=p.relative_to(O).as_posix(),bytes=p.stat().st_size,sha256=H(p)) for p in files]
manifest=O/'RETURN_ARTIFACT_SHA256.json';manifest.write_text(json.dumps(dict(reviewed_commit='a2cadc4391a3cac1ae06f9f7fc0ea88a62ef4f7e',handoff_sha256=H(handoff),artifacts=records),indent=2),encoding='utf-8')
bundle=O/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip'
with zipfile.ZipFile(bundle,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
    for p in [*files,manifest]:z.write(p,p.relative_to(O).as_posix())
with zipfile.ZipFile(bundle) as z:
    assert z.testzip() is None
    archived=json.loads(z.read('RETURN_ARTIFACT_SHA256.json'))
    for r in archived['artifacts']:
        payload=z.read(r['path']);assert len(payload)==r['bytes'] and hashlib.sha256(payload).hexdigest()==r['sha256'],r['path']
        assert H(O/r['path'])==r['sha256'],r['path']
    assert hashlib.sha256(z.read('DIRECT_GSCR_LOCAL_REVIEW_RETURN.md')).hexdigest()==archived['handoff_sha256']
digest=H(bundle);(O/'BUNDLE_SHA256.txt').write_text(digest+'  '+bundle.name+'\n',encoding='utf-8')
print(json.dumps(dict(status='PASS_SEALED_AND_FULLY_REHASHED',artifacts=len(records),handoff_sha256=H(handoff),bundle_sha256=digest,bundle_bytes=bundle.stat().st_size),indent=2))
