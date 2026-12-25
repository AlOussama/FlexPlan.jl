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
  qvars.update([q1,q2]);pairs[row]=(q1,q2,-rv.get(wr,0));bridge[row]=(head,t,w)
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
 # Positive hour/component test vectors provide cost-near edge allocation directions.
 import time
 from scipy.sparse.csgraph import connected_components
 pack=src if tag=='LPAC' else src.parent/(name+'_G3_outer_source')
 while not (pack/'export.json').is_file():time.sleep(15)
 target=J(pack/'export.json');assert target['case_sha256']==pf['case']['case_sha256'] and H(pack/'native.mps')==target['native_mps_sha256'] and H(pack/'native_columns.csv')==H(src/'native_columns.csv')
 if tag=='SOC':guide=D/'SOC/direct_sdp_pilot_local_polish/native_primal.npy'
 elif tag=='QCRM':guide=R/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost/native_primal.npy'
 else:guide=D/'LPAC/gfm_reclassification/native_primal.npy'
 xbase=np.load(guide);removed={int(z[1:]) for z in qvars|aux};keep=np.ones(nd,dtype=bool);keep[list(removed)]=False
 assert len(xbase)==sum(keep);x=np.full(nd,np.nan);x[keep]=xbase
 m=np.zeros((168,37,37));index=lambda z:int(z[1:])
 for (h,i),c in diag0.items():m[h-1,i-1,i-1]=math.fsum([float(c),*[float(q)*x[index(j)] for j,q in diag[h,i].items()]])
 for (h,i,j),c in off.items():m[h-1,i-1,j-1]=m[h-1,j-1,i-1]=float(c)
 pat=m[0].copy();np.fill_diagonal(pat,0);nc,labels=connected_components(csr_matrix(pat!=0),directed=False)
 v=np.ones((168,37));eig=np.linalg.eigvalsh(m)[:,0]
 for h in range(168):
  for cid in range(nc):
   idc=np.flatnonzero(labels==cid)
   if len(idc)==1:continue
   mat=m[h][np.ix_(idc,idc)];ew,ev=np.linalg.eigh(mat);u=ev[:,0];u*=np.sign(u.sum())
   if min(u)<=1e-12: # shifted nonsingular M-matrix, inverse times one is positive
    u=np.linalg.solve(mat+(max(0.,-ew[0])+1e-4)*np.eye(len(idc)),np.ones(len(idc)))
   assert min(u)>0 and np.isfinite(u).all()
   v[h,idc]=u/max(u)
 spent=np.zeros((168,37));bridge_error=0.;model_cone_defect=0.
 for row,(q1,q2,cc) in pairs.items():
  h,i=qnode[q1];_,j=qnode[q2];h-=1;i-=1;j-=1;offdiag=float(cc)
  q1v=-offdiag*(v[h,j]/v[h,i]);q2v=-offdiag*(v[h,i]/v[h,j]);spent[h,i]+=q1v;spent[h,j]+=q2v
  hh,tt,ww=bridge[row];hv=(q1v/2+q2v)/(2*float(a));tv=(q1v/2-q2v)/(2*float(a))
  for var,val in [(q1,q1v),(q2,q2v),(hh,hv),(tt,tv),(ww,offdiag)]:assert np.isnan(x[index(var)]);x[index(var)]=val
  bridge_error=max(bridge_error,abs(float(a)*(hv+tv)-q1v/2),abs(float(a)*(hv-tv)-q2v))
  model_cone_defect=max(model_cone_defect,math.hypot(tv,offdiag)-hv)
 assert np.isfinite(x).all()
 out=D/tag/'G3_search_anchor';out.mkdir(exist_ok=False)
 with (out/'native_primal.npy').open('xb') as f:np.save(f,x)
 rec=dict(role='Search reference for choosing outer supporting planes. Construction only, no optimization and no scientific primal acceptance claimed.',formulation=name,strength_method='G3',result_count=0,termination='ANALYTIC_REFERENCE',mps_sha256=target['native_mps_sha256'],case_sha256=target['case_sha256'],native_primal_sha256=H(out/'native_primal.npy'),original_G0_native_sha256=H(guide),original_unscaled_G3_sha256=H(src/'native.mps'),native_axis_sha256=H(src/'native_columns.csv'),original_cost_EUR_annualized=Week(tag).stats(xbase)['original_cost_EUR'],min_source_G0_eigenvalue=float(min(eig)),minimum_node_residual=float(np.min(np.diagonal(m,axis1=1,axis2=2)-spent)),max_native_head_norm_defect=model_cone_defect,max_native_bridge_equality_residual=bridge_error,allocation_variables=len(qvars),bridge_variables=len(aux),network_variables=len(xbase),checker_sha256=H(__file__))
 W(out/'outcome.json',rec);print(tag,str(out),rec['native_primal_sha256'],rec['minimum_node_residual'],flush=True)
if __name__=='__main__':go(sys.argv[1])
