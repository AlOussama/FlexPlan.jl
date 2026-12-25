import csv,hashlib,json,sys,shutil
from pathlib import Path
here=Path(__file__).resolve().parent;src=here/sys.argv[1];out=here/sys.argv[2];mode=sys.argv[3];out.mkdir(exist_ok=False)
def h(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
parent=here.parent/'QCRM_GOLD_PAIR_01/BASE/removed_g2_rows.csv'
g={row['mps_row'].encode():False for row in csv.DictReader(parent.open())}
assert len(g)==6216
meta=json.loads((src/'export.json').read_bytes());prof=json.loads((src/'profile.json').read_bytes());assert meta['native_mps_sha256']==h(src/'native.mps')
delta=0.0001
with (src/'native.mps').open('rb') as f,(out/'native.mps').open('xb') as target:
 for line in f:
  if not line.startswith(b' '):
   section=line.split()[0]
   if section==b'BOUNDS' and mode=='G2':
    for row,seen in g.items():
     if not seen:target.write(b'    RHS1  '+row+b'  '+str(delta).encode()+b'\n')
  elif section in (b'ROWS',b'COLUMNS',b'RHS'):
   k=line.split();row=k[1]
   if row in g:
    if section==b'ROWS':assert k[0]==b'G'
    if mode=='BASE':continue
    if section==b'RHS':
     assert not g[row];g[row]=True
     line=b'    RHS1  '+row+b'  '+repr(float(k[2])+delta).encode()+b'\n'
  target.write(line)
shutil.copyfile(src/'native_columns.csv',out/'native_columns.csv')
prof.update(strength_method=mode,G2_rows=6216 if mode=='G2' else 0,positive_G2_search_margin=delta if mode=='G2' else 0,source_model_sha256=meta['native_mps_sha256'],row_ledger_sha256=h(parent))
(out/'profile.json').write_text(json.dumps(prof,indent=2))
meta.update(profile_sha256=h(out/'profile.json'),native_mps_sha256=h(out/'native.mps'))
(out/'export.json').write_text(json.dumps(meta,indent=2));print('built',mode,meta['native_mps_sha256'])
