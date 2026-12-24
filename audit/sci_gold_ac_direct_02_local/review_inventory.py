"""Read-only original evidence inventory; output is a separate E: review directory."""
from pathlib import Path
import hashlib, json, os, subprocess, sys, re, collections, datetime
ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR')
ARCH=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
OUT=Path(sys.argv[1])
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def write(n,x):(OUT/n).write_text(json.dumps(x,indent=2,ensure_ascii=False),encoding='utf-8')
files=[]; index=collections.defaultdict(list)
for base in [ARCH,ROOT/'scripts/paper_a',ROOT/'src',ROOT/'test']:
    for p in sorted(base.rglob('*')):
        if not p.is_file() or '__pycache__' in p.parts:continue
        h=sha(p); rec=dict(path=str(p),bytes=p.stat().st_size,sha256=h,scope='archive' if p.is_relative_to(ARCH) else 'reviewed_source')
        files.append(rec);index[h].append(str(p))
for p in [ROOT/'Project.toml',ROOT/'Manifest.toml',ROOT/'Manifest-v1.11.toml',ROOT/'docs/paper_a/DIRECT_GSCR_REVIEW_RECEIPTS.json',OUT/'LOCAL_REVIEW_HANDOFF.md']:
    h=sha(p);files.append(dict(path=str(p),bytes=p.stat().st_size,sha256=h,scope='freeze'));index[h].append(str(p))
receipts=json.loads((ROOT/'docs/paper_a/DIRECT_GSCR_REVIEW_RECEIPTS.json').read_bytes()); checks=[]
for r in receipts:
    p=ARCH/r['path']; actual=sha(p) if p.is_file() else None
    checks.append(dict(**r,actual_sha256=actual,actual_bytes=p.stat().st_size if p.is_file() else None,status='PASS' if actual==r['sha256'] and p.stat().st_size==r['bytes'] else 'FAIL' if p.exists() else 'NOT_ACCESSIBLE'))
refs=[]
def walk(obj,source,key=''):
    if isinstance(obj,dict):
        for k,v in obj.items():walk(v,source,key+'/'+k)
    elif isinstance(obj,list):
        for i,v in enumerate(obj):walk(v,source,key+'/'+str(i))
    elif isinstance(obj,str) and re.fullmatch('[0-9a-fA-F]{64}',obj):
        refs.append(dict(source=source,key=key,sha256=obj,matching_files=index.get(obj,[]),status='HASH_FOUND' if obj in index else 'NOT_ACCESSIBLE_IN_INVENTORIED_ROOTS'))
for f in files:
    if f['path'].endswith('.json'):
        try:walk(json.loads(Path(f['path']).read_bytes()),f['path'])
        except (ValueError,UnicodeError):pass
profiles=[]
for p in ARCH.rglob('profile.json'):
    z=json.loads(p.read_bytes());profiles.append(dict(path=str(p),profile=z,eligible_direct='DIRECT_GSCR_PM0217_01' in str(p) and z.get('power_models_version')=='0.21.7'))
state={k:subprocess.check_output(['git',*args],cwd=ROOT,text=True).strip() for k,args in {'head':['rev-parse','HEAD'],'branch':['branch','--show-current'],'dirty':['status','--short'],'tracked_diff':['diff','--stat']}.items()}
write('ORIGINAL_EVIDENCE_MANIFEST.json',dict(reviewer='SCI-GOLD-AC-DIRECT-02-LOCAL',utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),archive=str(ARCH),state=state,receipt_checks=checks,files=files,recursive_hash_references=refs,profiles=profiles,reference_policy='HASH_FOUND means exact bytes exist, not proof of semantic provenance; unresolved hashes include historical sources and composite ledgers. Excludes old PowerModels 0.21.4 direct exports from accepted evidence.'))
write('INVENTORY_SUMMARY.json',dict(files=len(files),bytes=sum(f['bytes'] for f in files),receipts=checks,references=len(refs),unresolved=sum(not r['matching_files'] for r in refs)))
print(json.dumps(dict(files=len(files),receipts=[r['status'] for r in checks],unresolved=sum(not r['matching_files'] for r in refs))),flush=True)
