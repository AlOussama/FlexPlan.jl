from pathlib import Path
import subprocess,json,hashlib,csv,datetime
F=Path('D:/Projekte/Code/FlexPlan_A36_B1_OPT_FIX');A=F/'reports/a3_6/b1_opt_20261020';rel=A.relative_to(F).as_posix()
def git(*args):return subprocess.check_output(['git','-C',str(F),*args])
head=git('rev-parse','HEAD').decode().strip();assert head=='8d982224c407145a42bd800ec95f1a4840187eae'
remote=git('ls-remote','origin','refs/heads/fix/paper-a-a3-6-b1-opt-v1').decode().strip();assert remote.split()[0]==head
assert not git('status','--porcelain=v1').strip()
files=[]
for p in sorted(A.rglob('*')):
    if not p.is_file():continue
    path=p.relative_to(F).as_posix();blob=git('rev-parse',head+':'+path).decode().strip();data=git('cat-file','blob',blob)
    h=hashlib.sha256(data).hexdigest();assert h==hashlib.sha256(p.read_bytes()).hexdigest(),path
    files.append({'path':path,'git_blob':blob,'bytes':len(data),'sha256':h})
subprocess.run(['git','-C',str(F),'diff','--exit-code','e1e075626b38b478faf57efe62e557fc94753f00','e49b64216f82eefda77d6997ed68ed2d12c8ae78','--','src','scripts','Project.toml','Manifest-v1.10.toml'],check=True)
result={'verified_at_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'verified_evidence_commit':head,'verified_evidence_tree':git('rev-parse',head+'^{tree}').decode().strip(),'verified_remote_ref':remote,'production_code_commit':'910d44122a37d9ed2cca06940740b46706c73d40','branch':'fix/paper-a-a3-6-b1-opt-v1','metadata_fix_source_equivalence':{'pinned_code':'e1e075626b38b478faf57efe62e557fc94753f00','executed_descendant':'e49b64216f82eefda77d6997ed68ed2d12c8ae78','scope':['src','scripts','Project.toml','Manifest-v1.10.toml'],'git_diff_exit':0},'publication_receipt_note':'This receipt is committed additively after the verified evidence commit. Its own carrying commit cannot contain its own SHA. The final branch tip is independently checked after pushing this receipt.','artifact_files_verified_against_git_blobs':files,'no_PR_or_merge':True,'A3_closed':False,'AP4_ready':False}
(A/'publication_verification.json').write_text(json.dumps(result,indent=2))
inventory=[]
for p in sorted(A.rglob('*')):
    if p.is_file() and p.name not in ['directory_inventory.json','published_file_sha256.csv']:
        inventory.append({'path':p.relative_to(A).as_posix(),'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
(A/'directory_inventory.json').write_text(json.dumps(inventory,indent=2))
with (A/'published_file_sha256.csv').open('w',newline='',encoding='utf-8') as f:w=csv.DictWriter(f,['path','bytes','sha256']);w.writeheader();w.writerows(inventory)
print('Remote evidence commit',head,'and',len(files),'Git blob/size/SHA256 identities verified')
