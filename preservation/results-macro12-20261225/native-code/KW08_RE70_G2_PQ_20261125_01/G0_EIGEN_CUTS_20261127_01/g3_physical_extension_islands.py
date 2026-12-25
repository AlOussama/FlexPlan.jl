from g0_week import *
from fractions import Fraction as F
from collections import defaultdict,Counter
from g3_outer_formulation import loadreview

def selected(src, rowset=None, colset=None):
 out=defaultdict(dict);rhs={};se={};bounds=defaultdict(dict)
 with (src/'native.mps').open('rb') as f:
  for l in f:
   if not l[:1].isspace():
    sec=l.split()[0]
    if sec==b'QCMATRIX':break
    continue
   t=l.split()
   if sec==b'COLUMNS':
    c,r,v=t; keep=(rowset is not None and r in rowset) or (colset is not None and c in colset)
    if keep:assert c not in out[r];out[r][c]=F(float(v))
   elif sec==b'RHS' and rowset is not None and t[1] in rowset:rhs[t[1]]=F(float(t[2]))
   elif sec==b'ROWS' and rowset is not None and t[1] in rowset:se[t[1]]=t[0]
   elif sec==b'BOUNDS' and colset is not None and t[2] in colset:
    bounds[t[2]][t[0]]=F(float(t[3])) if len(t)==4 else None
 return out,rhs,se,bounds
def go(tag):
 name={'SOC':'SOC-WR','LPAC':'LPAC','QCRM':'QCRM'}[tag];src=R/'DIRECT_GSCR_PM0217_01'/(name+'_G3');pf=J(src/'profile.json');assert pf['power_models_version']=='0.21.7' and pf['strength_edge_cones']==8736
 read=loadreview(G/'independent_outer_math.py');p=read.parse(src/'native.mps');nd=J(src/'export.json')['variables'];last=b'V'+str(nd-1).encode();candidates={row:q for row,q in p['q'].items() if any(int(j[1:])>=nd-26208 for (j,k) in q)}
 assert len(candidates)==8736;row_kind=Counter();bridge={};aux=set()
 for row,q in candidates.items():
  d={j:F(float(a)) for (j,k),a in q.items() if j==k};h,=[j for j,v in d.items() if v==1];tails=[j for j,v in d.items() if v==-1]
  assert len(q)==len(d)==3 and len(tails)==2 and p['sense'][row]==b'G' and not p['a'][row] and float(p['rhs'].get(row,0))==0
  assert not aux.intersection(d);aux.update(d);bridge[row]=(h,tails)
 assert len(aux)==26208
 for row,q in p['q'].items():
  if row not in candidates:assert not any(a in aux or b in aux for a,b in q)
 del p
 associations,_,_,ab=selected(src,colset=aux)
 colrows=defaultdict(set)
 for row,cols in associations.items():
  for c in cols:colrows[c].add(row)
 affine,rv,ss,_=selected(src,rowset=set(associations));pairs={};qvars=set();a=F(float('7.0710678118654746e-01'));assert 2*a*a<1
 for row,(head,tail) in bridge.items():
  assert len(colrows[head])==2 and not ab[head];t,w=sorted(tail,key=lambda z:-len(colrows[z]))
  assert colrows[t]==colrows[head] and len(colrows[w])==1 and set(ab[t])==set(ab[w])=={b'FR'}
  q12={}
  for r0 in colrows[head]:
   dd=affine[r0];assert len(dd)==3 and ss[r0]==b'E' and dd[head]==-a and rv.get(r0,0)==0
   qv,=set(dd)-{head,t};z=dd[qv];assert (z==F(1,2) and dd[t]==-a) or (z==1 and dd[t]==a)
   q12[z]=qv
  wr,=colrows[w];assert affine[wr]=={w:-1} and ss[wr]==b'E'
  q1,q2=q12[F(1,2)],q12[1];assert q1 not in qvars and q2 not in qvars
  qvars.update([q1,q2]);pairs[row]=(q1,q2,-rv.get(wr,0))
 assert len(qvars)==17472
 del affine
 qr,_,_,qbounds=selected(src,colset=qvars);nodes=set(qr)-set(associations);assert 0<len(nodes)<=6216
 assert all(not bounds or (set(bounds)=={b'LO'} and bounds[b'LO']==0) for bounds in qbounds.values())
 na,rb,ss,_=selected(src,rowset=nodes);axis={int(z['index']):b'V'+z['native'].encode() for z in rows(src/'native_columns.csv')}
 diag=defaultdict(dict);diag0={};off={};data=src/'audit_terms.csv'
 for z in rows(data):
  if z['metric']!='M':continue
  i,j=map(int,z['id'].split('_'));hh=int(z['hour']);idx=int(z['index']);c=F(float(z['coefficient']))
  if i!=j:
   assert idx==0 and c<=0
   if c:off[hh,i,j]=c
  elif idx:
   assert axis[idx] not in diag[hh,i];diag[hh,i][axis[idx]]=c
  else:diag0[hh,i]=c
 assert len(off)==8736 and len(diag0)==6216
 keys={(di,tuple(sorted(diag[k].items()))):k for k,di in diag0.items()};assert len(keys)==6216
 qnode={};seen=set();offset={}
 for nr in nodes:
  s=1 if ss[nr]==b'G' else -1;assert ss[nr] in (b'G',b'L')
  primary={k:s*v for k,v in na[nr].items() if k not in qvars};key=(-s*rb.get(nr,0),tuple(sorted(primary.items())));addr=keys[key]
  assert addr not in seen;seen.add(addr);h,i=addr;start=int(nr[1:])-i;assert h not in offset or offset[h]==start;offset[h]=start
  for c,v in na[nr].items():
   if c in qvars:assert s*v==-1 and c not in qnode;qnode[c]=addr
 missing=set(diag0)-seen;isolated=[]
 for h,i in missing:
  assert all(hh!=h or i not in (u,v) for hh,u,v in off)
  isolated.append((b'R'+str(offset[h]+i).encode(),h,i))
 ia,ir,si,_=selected(src,rowset={z[0] for z in isolated})
 for nr,h,i in isolated:
  assert nr not in nodes and si[nr] in (b'G',b'L');sg=1 if si[nr]==b'G' else -1
  assert {k:sg*v for k,v in ia[nr].items()}==diag[h,i] and -sg*ir.get(nr,0)==diag0[h,i]
  nodes.add(nr);seen.add((h,i))
 assert len(nodes)==len(seen)==6216 and set(qnode)==qvars
 checked=set()
 for q1,q2,v in pairs.values():
  h,i=qnode[q1];h2,j=qnode[q2];assert h==h2 and i<j and off[h,i,j]==v and (h,i,j) not in checked;checked.add((h,i,j))
 assert checked==set(off)
 rec=dict(status='EXACT_PHYSICAL_G0_TO_NATIVE_G3_STRENGTH_EXTENSION',reviewer='/root/math_r',source_case_sha256=pf['case']['case_sha256'],source_M_sha256=H(data),native_G3_sha256=H(src/'native.mps'),source_code_sha256=H(__file__),native_axis_sha256=H(src/'native_columns.csv'),edges=8736,node_rows=6216,q_allocations=17472,new_native_SOC_bridge_columns=26208,rotation_native_dyad=str(a),two_a_squared=str(2*a*a),scope='Strength block only. Each actual canonical node budget equals its original affine Mii minus the incident oriented q allocations. Every fixed offdiagonal Mij matches the exact 2x2 lift. For a PSD symmetric Z-matrix every connected irreducible component admits a positive scaling with Mr>=0 (positive smallest-eigenvalue eigenvector), so choose q_i=|Mij|r_j/r_i on each edge. Their product equals Mij^2. Since native equations require q_i*q_j>=2 a^2 Mij^2 with exact 2a^2<1 and free rotated tails, a feasible extension exists including at singularity. Diagonal and isolated nodes use nonnegative Mii. Ordinary non-strength network identities require their own base comparison.')
 out=D/tag;out.mkdir(exist_ok=True)
 axisfile=out/'native_G3_only_rows_cols.npz'
 with axisfile.open('xb') as f:np.savez_compressed(f,dropped=np.array(sorted(int(v[1:]) for v in aux|qvars)),node=np.array(sorted(nodes)),bridge=np.array(sorted(associations)),cone=np.array(sorted(candidates)))
 rec.update(deletion_axes_sha256=H(axisfile),isolated_node_constraints=len(missing))
 W(out/'physical_G0_to_native_G3_strength.json',rec);print(tag,rec['status'],flush=True)
if __name__=='__main__':go(sys.argv[1])

