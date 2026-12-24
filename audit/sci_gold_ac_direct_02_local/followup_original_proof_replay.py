"""Recover and replay SHA-pinned original proof programs; no optimization."""
from pathlib import Path
import hashlib,json,sys,os,shutil,zipfile,runpy,datetime,traceback,ast,importlib.util
O=Path(sys.argv[1]).resolve();ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR');R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01');P=O.with_name('SCI_GOLD_AC_DIRECT_02_LOCAL_20261127_01')
def H(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def J(p):return json.loads(p.read_bytes())
def W(n,x):(O/n).write_text(json.dumps(x,indent=2,ensure_ascii=False),encoding='utf-8')
if sys.argv[2]=='prepare':
    assert O.drive.upper()=='E:' and not O.exists()
    assert shutil.disk_usage(O.parent).free>100*1024**2
    O.mkdir();(O/'write_probe.tmp').write_text('probe');(O/'write_probe.tmp').unlink()
    previous=P/'SCI_GOLD_AC_DIRECT_02_LOCAL_RETURN.zip'
    assert H(previous)=='6d5ac5791876e56740b96185992b22ad3dce21ab2fe524d195a37b08dce4b0ac'
    with zipfile.ZipFile(previous) as z:
        for n in z.namelist():assert (O/n).resolve().is_relative_to(O)
        z.extractall(O)
    prior=O/'prior_return';prior.mkdir()
    for name in ['DIRECT_GSCR_LOCAL_REVIEW_RETURN.md','FINDINGS.csv','BOUND_AND_POINT_AUDIT.csv','MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json','ORIGINAL_EVIDENCE_MANIFEST.json','RETURN_ARTIFACT_SHA256.json']:
        shutil.copy2(O/name,prior/name)
    dst=O/'recovered_original_proofs';dst.mkdir()
    wanted=J(R/'QCRM_GOLD_PAIR_01/independent_qcrm_from_soc_outer.json')['proof_programs_lf_sha256'];proofs=[]
    for i,pin in enumerate(wanted,1):
        p=ROOT/'audit/sci_gold_ac_direct_02_local'/f'recovered_qcrm_proof_{i}.py';assert H(p)==pin
        tree=ast.parse(p.read_bytes());assert not any(isinstance(n,ast.Call) and isinstance(n.func,ast.Attribute) and n.func.attr.lower() in ('optimize','optimize_','solve') for n in ast.walk(tree))
        shutil.copy2(p,dst/p.name);proofs.append(dict(path=str(dst/p.name),bytes=p.stat().st_size,sha256=pin,status='PASS_EXACT_ORIGINAL_PROGRAM_RECOVERED'))
    shutil.copy2(ROOT/'audit/sci_gold_ac_direct_02_local/followup_recovered_receipt_command.txt',dst/'ORIGINAL_RECEIPT_CREATION_COMMAND.txt')
    W('FOLLOWUP_RECOVERY_PROVENANCE.json',dict(parent_thread='01a2000b-72eb-7ad0-b6fb-794cca143b6b',parent_title='Paper A Wochenlauf korrigieren',original_math_reviewer_thread='01a2000c-0310-75d3-9dc2-7033a9f6ee73',original_turn='01a219c3-fcd8-7720-ba45-6398d92ab06f',receipt_creation_item='exec-cf92e425-4647-42e1-9a0a-c968227a3da6',receipt=str(R/'QCRM_GOLD_PAIR_01/independent_qcrm_from_soc_outer.json'),receipt_sha256=H(R/'QCRM_GOLD_PAIR_01/independent_qcrm_from_soc_outer.json'),prior_bundle_sha256=H(previous),prior_handoff_sha256=H(prior/'DIRECT_GSCR_LOCAL_REVIEW_RETURN.md'),proof_programs=proofs,free_bytes=shutil.disk_usage(O).free,write_probe='PASS',scope='Original Python strings recovered from recorded inline receipt creation command. Shell quoting removed; exact LF SHA256 matches all three pre-existing receipt hashes. No new method or solver execution.'))
    print('PREPARED',O,flush=True);sys.exit(0)
sys.dont_write_bytecode=True
def guard(event,args):
    if event=='open':
        p,m,flags=args
        if isinstance(p,(str,bytes,os.PathLike)) and ((isinstance(m,str) and any(c in m for c in 'wax+')) or flags & (os.O_WRONLY|os.O_RDWR|os.O_CREAT|os.O_TRUNC)):
            if not Path(p).resolve().is_relative_to(O):raise PermissionError('Original evidence is read-only: '+str(p))
    if event in ('os.remove','os.rename','os.rmdir','os.mkdir') and not Path(args[0]).resolve().is_relative_to(O):raise PermissionError('Original evidence mutation prohibited')
sys.addaudithook(guard)
if sys.argv[2]=='transfer':
    g=R/'G0_EIGEN_CUTS_20261127_01';sys.path.insert(0,str(g))
    destination=O/'recovered_transfer';(destination/'SOC').mkdir(parents=True,exist_ok=True)
    source=P/'reused_soc_stage_retry/SOC/g0_certified_lower_boxdiag_PM0217.json'
    shutil.copy2(source,destination/'SOC/g0_certified_lower_boxdiag_PM0217.json')
    spec=importlib.util.spec_from_file_location('followup_original_M_transfer',g/'qcrm_transfer_g0_boxdiag.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
    m.D=destination
    def save(p,rec):
        target=destination/'QCRM'/Path(p).name;target.parent.mkdir(exist_ok=True)
        target.write_text(json.dumps(rec,indent=2),encoding='utf-8')
    m.W=save;m.go()
    certificate=J(destination/'QCRM/g0_certified_lower_boxdiag_PM0217.json')
    assert certificate['G0_lower_EUR_annualized']==127395770699 and certificate['source_terms_checked']==185900 and certificate['constants']==118104
    print('PASS ORIGINAL G0 MATRIX TRANSFER; FRESH SOC CERTIFICATE',H(source),flush=True)
    sys.exit(0)
source_manifest=J(P/'ORIGINAL_EVIDENCE_MANIFEST.json');index={Path(z['path']).resolve():z for z in source_manifest['files']}
inputs=[R/x for x in ['CONFIRMED_QBOX/SOC-WR_native/native.mps','CONFIRMED_QBOX/QCRM_native/native.mps','CONFIRMED_QBOX/SOC-WR_native/terminal_coordinates.csv','CONFIRMED_QBOX/QCRM_native/terminal_coordinates.csv','BASE_PAIR_20261126/SOC-WR/native.mps','QCRM_GOLD_PAIR_01/BASE/native.mps','GOLD_PAIR_20261126_01/SOC_BASE_outer/native.mps','GOLD_PAIR_20261126_01/SOC_G2_outer/native.mps','BASE_PAIR_20261126/SOC-WR/removed_g2_rows.csv','QCRM_GOLD_PAIR_01/BASE/removed_g2_rows.csv']]
bindings=[]
for p in inputs:
    z=index[p.resolve()];assert H(p)==z['sha256'] and p.stat().st_size==z['bytes'];bindings.append(dict(path=str(p),sha256=z['sha256'],bytes=z['bytes']))
results=[]
for i in [1,2,3]:
    program=O/'recovered_original_proofs'/f'recovered_qcrm_proof_{i}.py'
    print('BEGIN ORIGINAL PROOF',i,H(program),flush=True)
    try:
        runpy.run_path(str(program),run_name='__main__');results.append(dict(program=i,status='PASS',sha256=H(program)))
    except Exception as e:
        traceback.print_exc();results.append(dict(program=i,status='FAIL',error=repr(e),traceback=traceback.format_exc()))
    W('RECOVERED_PROOF_EXECUTION.json',dict(results=results,input_bindings=bindings,scope='Reexecuted original asserted binary64/rational supporting-LP implication proof, no optimizer. Full finite SOC-QCP set inclusion is a separate unproved claim.'))
    print('END ORIGINAL PROOF',i,results[-1]['status'],flush=True)
assert all(z['status']=='PASS' for z in results)
for z in bindings:assert H(Path(z['path']))==z['sha256']
print('ALL THREE ORIGINAL PROOFS PASS; INPUT HASHES UNCHANGED',flush=True)
