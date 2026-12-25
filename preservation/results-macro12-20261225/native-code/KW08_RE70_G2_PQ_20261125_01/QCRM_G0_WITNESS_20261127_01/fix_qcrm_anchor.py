import hashlib,json,shutil,sys
from pathlib import Path
import numpy as np
here=Path(__file__).resolve().parent
r=here.parent/'QCRM_GOLD_PAIR_01'
pin=lambda p:hashlib.file_digest(open(p,'rb'),'sha256').hexdigest()
raw=r/'G2_scaled'; src=r/'G2_baseguid_inner'; anchor=r/'BASE_anchor'
out=here/'angle_vm_model';out.mkdir(exist_ok=False)
meta=json.loads((src/'export.json').read_bytes()); prof=json.loads((src/'profile.json').read_bytes())
assert pin(src/'native.mps')==meta['native_mps_sha256']
p=json.loads((anchor/'outcome.json').read_bytes()); x=np.load(anchor/'native_primal.npy',allow_pickle=False)
assert pin(anchor/'native_primal.npy')==p['native_primal_sha256'] and prof['anchor_sha256']==p['native_primal_sha256']
uni=set(); affine=set(); data=[]
with (raw/'native.mps').open('rb') as f:
 for line in f:
  k=line.split()
  if not line.startswith(b' '):
   if data and row in affine:
    assert len(data)==1 and data[0][0]==data[0][1]
    uni.add(data[0][0])
   data=[]; sec=k[0]
   if sec==b'QCMATRIX':row=k[1]
  elif sec==b'COLUMNS' and k[1].startswith(b'qc'): affine.add(k[1])
  elif sec==b'QCMATRIX':data.append(k)
assert len(uni)==14952,len(uni)
bounds={}
with (src/'native.mps').open('rb') as f,(out/'native.mps').open('xb') as g:
 for line in f:
  if not line.startswith(b' '):
   sec=line.split()[0]
   if sec==b'ENDATA':
    for col in sorted(uni,key=lambda a:int(a[1:])):
     lo,hi=bounds.get(col,(0.,float('inf')))
     v=float(np.clip(x[int(col[1:])],lo,hi))
     g.write(b' FX BND1  '+col+b'  '+repr(v).encode()+b'\n')
  elif sec==b'BOUNDS':
   k=line.split(); col=k[2]
   if col in uni:
    lo,hi=bounds.get(col,(0.,float('inf')))
    if k[0]==b'LO':lo=float(k[3])
    elif k[0]==b'UP':hi=float(k[3])
    elif k[0]==b'FR':lo,hi=-float('inf'),float('inf')
    elif k[0]==b'MI':lo=-float('inf')
    elif k[0]==b'FX':lo=hi=float(k[3])
    else:raise ValueError(k)
    bounds[col]=lo,hi;continue
  g.write(line)
shutil.copyfile(src/'native_columns.csv',out/'native_columns.csv')
prof.update(search_fix='QCRM angle difference and bus magnitude at BASE anchor',search_fixed_columns=len(uni),source_inner_mps_sha256=meta['native_mps_sha256'])
(out/'profile.json').write_text(json.dumps(prof,indent=2))
meta.update(profile_sha256=pin(out/'profile.json'),native_mps_sha256=pin(out/'native.mps'))
(out/'export.json').write_text(json.dumps(meta,indent=2))
print('built',out,len(uni),meta['native_mps_sha256'],flush=True)
