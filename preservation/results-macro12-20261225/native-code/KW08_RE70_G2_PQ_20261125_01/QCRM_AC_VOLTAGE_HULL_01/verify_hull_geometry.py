"""Reconstruct every terminal from the individual exact pi-section states and solver weights."""
from build_hull import D,R,S,F,guide,rows,J,sha
from collections import defaultdict
import numpy as np,math,json,sys
p=D/'candidate/native_primal.npy';z=np.load(p,allow_pickle=False)
s=np.load(D/'solve/native_primal.npy',allow_pickle=False);assert np.array_equal(s[:len(z)],z)
g=np.load(guide/'native_primal.npy',allow_pickle=False)
mp={int(a['index']):int(a['native']) for a in rows(S/'native_columns.csv')}
ctx=J(R/'CONFIRMED_QBOX/AC_CASE/case.json')['nw']['1']['branch']
terms=defaultdict(list)
for e in rows(S/'terminal_coordinates.csv'):
 if e['type']=='branch':terms[int(e['hour'])].append(e)
st={h:min(int(e['p_index']) for e in a)-475 for h,a in terms.items()}
# The from-terminal equality contains wr, wi and the local squared voltage.
columns={mp[int(z['p_index'])]:int(z['id']) for z in terms[1] if int(z['p_index'])<528}
firstrows=defaultdict(list)
with (S/'native.mps').open('rb') as f:
 for line in f:
  k=line.split()
  if not line.startswith(b' '):sec=k[0]
  elif sec==b'COLUMNS':
   col=int(k[0][1:])
   if col>682:break
   firstrows[k[1]].append(col)
pair={}
for cols in firstrows.values():
 v=set(cols)
 if len(v)==4 and len(v&columns.keys())==1:
  wr=[j for j in v if 111<=j<163];wi=[j for j in v if 163<=j<215]
  if len(wr)==len(wi)==1:
   assert wi[0]-wr[0]==52
   pc=next(iter(v&columns.keys()));pair[wr[0]-111]=(columns[pc],pc-475)
assert len(pair)==52
L=J(D/'model/angle_limits.json');pos=len(z)
maxes=defaultdict(float);counts=defaultdict(int)
for h in range(1,169):
 off=mp[st[h]]
 for j,(bid,branch_ix) in sorted(pair.items()):
  lo,hi=L[str(j)];ds=[lo,.45*lo,.45*hi,hi];guide_d=float(np.clip(g[off+215+j],lo,hi))
  if abs(guide_d)>1e-4 and min(abs(guide_d-k) for k in ds)>1e-4:ds.append(guide_d)
  weight=s[pos:pos+len(ds)];pos+=len(ds);weight=np.r_[1.-sum(weight),weight]
  counts['mixed_branch_hours']+=int(np.count_nonzero(weight>1e-6)>1)
  maxes['weight_negativity']=max(maxes['weight_negativity'],-min(weight))
  a=np.asarray([0.]+ds);v=np.exp(1j*a);b=ctx[str(bid)]
  adm=(1/complex(b['br_r'],b['br_x'])).conjugate()
  pf=complex(b['g_fr'],-b['b_fr'])+adm*(1-v);pt=complex(b['g_to'],-b['b_to'])+adm*(1-v.conjugate())
  maxes['endpoint_rate_ratio']=max(maxes['endpoint_rate_ratio'],max(abs(pf))/b['rate_a'],max(abs(pt))/b['rate_a'])
  counts['rank_one_branch_endpoints']+=len(ds)+1
  e=weight@v
  maxes['rank_one_defect']=max(maxes['rank_one_defect'],1-abs(e)**2)
  expect=[(111+j,e.real),(163+j,e.imag),(215+j,weight@a),(267+j,1),(319+j,e.real),(371+j,e.imag),(423+j,weight@np.abs(pf)**2)]
  for k,val in expect:
   group='QCRM_coordinates' if k<423 else 'current_pu_squared'
   maxes[group]=max(maxes[group],abs(z[off+k]-val))
  valf,valt=weight@pf,weight@pt
  for k,val in [(475,valf.real),(527,valt.real),(579,valf.imag),(631,valt.imag)]:
   maxes['terminal_pq_pu']=max(maxes['terminal_pq_pu'],abs(z[off+k+branch_ix]-val))
assert pos==len(s)
ok=maxes['endpoint_rate_ratio']<=1 and maxes['QCRM_coordinates']<1e-6 and maxes['current_pu_squared']<1e-6 and maxes['terminal_pq_pu']<1e-7 and maxes['weight_negativity']<1e-7
res=dict(ok=bool(ok),scope='original QCRM coordinates reproduced by convex mixtures of exact branch states; individual mixtures need not be rank-one AC realizations',case_sha256=sha(R/'CONFIRMED_QBOX/AC_CASE/case.json'),original_point_sha256=sha(p),search_point_sha256=sha(D/'solve/native_primal.npy'),source_code_sha256=sha(__import__('pathlib').Path(__file__)),counts=dict(counts),maxima=dict(maxes))
with (D/'candidate/hull_geometry.json').open('x') as f:json.dump(res,f,indent=2,allow_nan=False)
print(res,flush=True)
if not ok:sys.exit(1)
