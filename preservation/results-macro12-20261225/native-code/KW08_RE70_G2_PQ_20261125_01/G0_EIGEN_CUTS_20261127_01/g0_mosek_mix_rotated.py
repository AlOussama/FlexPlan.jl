from g0_week import *
from collections import defaultdict,Counter
from datetime import datetime,timezone
def facts(folder):
 states={};counts=Counter()
 for z in rows(folder/'audit_terms.csv'):
  m=z['metric']
  if m in ('M','G0','G2','G3'):continue
  if m not in states:states[m]=[0,0]
  # Two commutative digest accumulators permit independent export ordering differences.
  item=repr((m,int(z['hour']),z['id'],int(z['index']),float(z['coefficient']).hex())).encode()
  k=int.from_bytes(hashlib.sha256(item).digest(),'big');states[m][0]+=k;states[m][1]^=k;counts[m]+=1
 return {k:[counts[k],hex(a),hex(b)] for k,(a,b) in states.items()}
def go(stage):
 w=Week('SOC');src=R/('DIRECT_GSCR_20261127_01' if stage=='pilot' else 'DIRECT_GSCR_PM0217_01')/'SOC-WR_G0'
 pr=J(src/'profile.json');assert pr['case']['case_sha256']==w.meta['case_sha256'] and pr['strength_method']=='G0' and pr['variables']==445795
 for a,b in zip(rows(src/'terminal_coordinates.csv'),rows(w.src/'terminal_coordinates.csv'),strict=True):assert a==b
 fs,fd=facts(src),facts(w.src);assert fs==fd,(fs.keys(),fd.keys())
 mp={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')};point=np.full(w.meta['variables'],np.nan);n=0
 for z in rows(src/'primal.csv'):
  j=int(z['index']);n+=1;assert j==n;point[mp[j]]=float(z['value'])
 assert n==len(mp)==445795
 # Gurobi's quadratic row bridge appended 87,360 variables beyond the JuMP axes.
 # Recover each value from its original defining equality or fixed native bound.
 from g0_dual_domain import module
 native=G/'SOC_BASE_outer/native.mps'
 A,b,s,lo,hi,c,co=module().parse(native,len(point))
 fixed=np.isnan(point)&(lo==hi)&np.isfinite(lo);point[fixed]=lo[fixed]
 derivations=[['fixed',int(sum(fixed))]];ids=np.flatnonzero(s==0);eq=A[ids];rhs=b[ids]
 for it in range(15):
  unknown=np.isnan(point)
  if not np.any(unknown):break
  touched=eq[:,unknown].tocsr();pick=np.flatnonzero(np.diff(touched.indptr)==1)
  if not len(pick):break
  hits={}
  for row in pick:
   b0,b1=eq.indptr[row:row+2];cols=eq.indices[b0:b1];cs=eq.data[b0:b1];jj,=cols[unknown[cols]];k=cs[cols==jj][0]
   val=math.fsum([rhs[row],*[-v*point[j] for j,v in zip(cols,cs) if j!=jj]])/k
   assert jj not in hits or abs(hits[jj]-val)<1e-6;hits[jj]=val
  for j,v in hits.items():point[j]=v
  derivations.append(['equality',len(hits)])
 unknown=np.isnan(point)
 if unknown.any():
  from scipy.sparse.linalg import spsolve
  au=eq[:,unknown].tocsr();mask=np.diff(au.indptr)>0;block=au[mask]
  assert block.shape==(17472,17472) and (np.diff(block.indptr)==2).all()
  target=rhs[mask]-eq[mask]@np.nan_to_num(point,nan=0.)
  point[unknown]=spsolve(block.tocsc(),target)
  assert np.max(abs(block@point[unknown]-target))<1e-10
  derivations.append(['invertible_paired_rotation',int(unknown.sum())])
 assert np.isfinite(point).all(),(derivations,int(sum(np.isnan(point))))
 del eq,A
 _,guide=w.parents()
 for t in ([0.001] if len(sys.argv)<3 else [float(sys.argv[2])]):
  out=D/'SOC'/('direct_sdp_'+stage+'_mix_'+str(t).replace('.','p'));out.mkdir(exist_ok=False)
  x=(1-t)*point+t*guide
  with (out/'native_primal.npy').open('xb') as f:np.save(f,x)
  W(out/'mix_binding.json',dict(source_case_sha256=w.meta['case_sha256'],source_primary_primal_sha256=H(src/'primal.csv'),axis_sha256=H(w.src/'native_columns.csv'),source_terminal_SHA=H(src/'terminal_coordinates.csv'),target_terminal_SHA=H(w.src/'terminal_coordinates.csv'),common_original_cost_P_Q_energy_full_terms=fs,source_PowerModels=pr['power_models_version'],target_PowerModels='0.21.7',guide_sha256=H(G/'SOC_G2_polished/native_primal.npy'),guide_fraction=t,bridge_derivation_counts=derivations,affine_BASE_outer_SHA=H(native),unqualified_source_cost_statistics=w.stats(point),new_primal_sha256=H(out/'native_primal.npy'),review_code_sha256=H(__file__)))
  print(str(out),flush=True)
if __name__=='__main__':go(sys.argv[1])

