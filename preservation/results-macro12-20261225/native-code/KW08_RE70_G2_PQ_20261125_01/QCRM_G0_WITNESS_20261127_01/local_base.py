import collections,json,math,hashlib,shutil,sys
from pathlib import Path
import numpy as np
here=Path(__file__).resolve().parent;r=here.parent/'QCRM_GOLD_PAIR_01';src=r/'BASE_scaled';out=here/'local_base_model';out.mkdir(exist_ok=False)
def h(p):
 with p.open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()
def load(d):
 o=json.loads((d/'outcome.json').read_bytes());assert h(d/'native_primal.npy')==o['native_primal_sha256'];return np.load(d/'native_primal.npy'),o['native_primal_sha256']
a,ah=load(r/'BASE_anchor');b,bh=load(here/'flat_base_cost');t=.01;x=(1-t)*a+t*b;meta=json.loads((src/'export.json').read_bytes());prof=json.loads((src/'profile.json').read_bytes());assert h(src/'native.mps')==meta['native_mps_sha256']
def idx(v):return int(v[1:])
sense={};aff={};terms=collections.defaultdict(list);rhs={};ds={}
def radius(v,d):
 ds[v]=min(ds.get(v,math.inf),d)
with (src/'native.mps').open('rb') as s:
 for line in s:
  k=line.split()
  if not line.startswith(b' '):
   sec=k[0]
   if sec==b'QCMATRIX':row=k[1]
  elif sec==b'ROWS' and k[1].startswith(b'qc'):sense[k[1]]=1 if k[0]==b'L' else -1
  elif sec==b'COLUMNS' and k[1] in sense:aff[k[1]]=(k[0],float(k[2]))
  elif sec==b'RHS' and k[1] in sense:rhs[k[1]]=float(k[2])
  elif sec==b'QCMATRIX':terms[row].append((k[0],k[1],float(k[2])))
assert len(terms)==len(sense)==41160
for row,j in terms.items():
 if len(j)==1:
  v,u,c=j[0];assert v==u;radius(v,.002)
 elif len(j)==2:
  for v,u,c in j:
   assert v==u;radius(v,.015+.001*abs(x[idx(v)]))
 else:
  assert len(j)==4
  for v,u,c in j:
   if v==u:radius(v,.015+.001*abs(x[idx(v)]))
   else:
    radius(v,.0003 if .85<=x[idx(v)]<=1.15 else .02+.001*abs(x[idx(v)]))
columns=collections.defaultdict(list);limits={}
for row,j in terms.items():
 s=sense[row];coef=collections.defaultdict(float);y=[];rem=[]
 for v,u,c in j:
  xv=x[idx(v)];xu=x[idx(u)];coef[v]+=s*c*xu;coef[u]+=s*c*xv;y.append(s*c*xv*xu);rem.append(abs(c)*ds[v]*ds[u])
 if row in aff:
  v,c=aff[row];coef[v]+=s*c
 for v,c in coef.items():
  if c:columns[v].append((row,c))
 limits[row]=s*rhs.get(row,0.)+math.fsum(y)-math.fsum(rem)-1e-10
boxes={};seen=set()
with (src/'native.mps').open('rb') as s,(out/'native.mps').open('xb') as wr:
 for line in s:
  if not line.startswith(b' '):
   sec=line.split()[0]
   if sec==b'BOUNDS':
    for row,val in limits.items():wr.write(b'    RHS1 '+row+b' '+repr(float(val)).encode()+b'\n')
   elif sec==b'QCMATRIX':
    for v,d in sorted(ds.items()):
     lo,hi=boxes.get(v,(0.,math.inf)); xv=x[idx(v)];lo=max(lo,xv-d);hi=min(hi,xv+d);assert lo<=hi,(v,xv,d,lo,hi)
     for sense2,lim in [(b'LO',lo),(b'UP',hi)]:wr.write(b' '+sense2+b' BND1 '+v+b' '+repr(float(lim)).encode()+b'\n')
    wr.write(b'ENDATA\n');break
  else:
   k=line.split();row=k[1]
   if sec==b'ROWS' and row in sense:line=b' L  '+row+b'\n'
   if sec==b'COLUMNS':
    for sr,c in columns.pop(k[0],[]):wr.write(b'    '+k[0]+b' '+sr+b' '+repr(float(c)).encode()+b'\n')
    if row in sense:continue
   if sec==b'RHS':
    if row in sense:continue
    if abs(float(k[2])-.7*meta['demand_MWh'])<1e-5:line=b'    RHS1 '+row+b' '+repr(float(k[2])+.5).encode()+b'\n'
   if sec==b'BOUNDS' and k[2] in ds:
    v=k[2];lo,hi=boxes.get(v,(0.,math.inf))
    if k[0]==b'LO':lo=float(k[3])
    elif k[0]==b'UP':hi=float(k[3])
    elif k[0]==b'FR':lo,hi=-math.inf,math.inf
    elif k[0]==b'MI':lo=-math.inf
    elif k[0]==b'FX':lo=hi=float(k[3])
    else:raise ValueError(k)
    boxes[v]=lo,hi;continue
  wr.write(line)
assert not columns
shutil.copyfile(src/'native_columns.csv',out/'native_columns.csv')
prof.update(strength_method='BASE',local_search='box upper quadratic Taylor remainder, all source linear equalities retained, original-model replay required',source_sha256=meta['native_mps_sha256'],anchor_primal_sha256=ah,flat_primal_sha256=bh,flat_fraction=t,quadratic_rows=len(terms),trust_coordinates=len(ds))
(out/'profile.json').write_text(json.dumps(prof,indent=2));meta.update(profile_sha256=h(out/'profile.json'),native_mps_sha256=h(out/'native.mps'))
(out/'export.json').write_text(json.dumps(meta,indent=2));print('model',len(ds),meta['native_mps_sha256'])
