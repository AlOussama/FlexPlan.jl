"""Re-evaluate arbitrary numerical outer-LP duals on the exact G0 Lagrangian, replacing search cuts by their true PSD forms."""
from g0_week import *
from g0_dual_domain import module
from fractions import Fraction as F
from collections import defaultdict
from datetime import datetime,timezone
def run(tag,ix):
 w=Week(tag);d=D/tag/'adaptive_outer';result=J(d/f'iteration_{ix}.json');dual=d/f'dual_{ix}.npz';assert H(dual)==result['dual_sha256']
 src=R/'DIRECT_GSCR_PM0217_01'/({'LPAC':'LPAC','SOC':'SOC-WR'}[tag]+'_G3');pr=J(src/'profile.json');assert pr['power_models_version']=='0.21.7'
 ae=G/(tag+'_BASE_outer')/'native.mps';cert=J(G/'independent_outer_final.json')['cases'][tag+'_BASE'];assert H(ae)==cert['outer_MPS_SHA256']==result['solver_input_sha256']
 mod=module();A,b,se,lo,hi,c,co=mod.parse(ae,w.meta['variables']);z=np.load(dual);pi=z['Pi'];nbase=len(b);assert nbase==int(z['original_rows']) and len(pi)==nbase+int(z['cut_rows'])
 pi0=pi[:nbase].copy();pi0[pi0*se<0]=0;omega=np.maximum(pi[nbase:],0)
 hist=mod.infer(A,b,se,lo,hi);res=[mod.exact(s) for s in c];bound=F(co)
 for j in np.flatnonzero(pi0):
  u=mod.exact(pi0[j]);bound+=u*mod.exact(b[j])
  p,q=A.indptr[j:j+2]
  for k in range(p,q):res[A.indices[k]]-=u*mod.exact(A.data[k])
 diagonal=defaultdict(F);offdual=defaultdict(F);seed=hashlib.sha256();base,r=passive();edges=list(zip(*np.where(np.triu(base,1)<0)))
 with (d/'cut_vectors.jsonl').open('rb') as ff:
  for wi,l in zip(omega,ff):
   seed.update(l)
   if not wi:continue
   h,u,_,_=json.loads(l);t=F(float(wi),) / (65536**2)
   for j in range(37):
    if u[j]:diagonal[h,j]+=t*(u[j]**2)
   for j,k in edges:
    if u[j] and u[k]:offdual[h,j,k]+=t*2*u[j]*u[k]
 a0=J(D/tag/'g0_certified_lower_PM0217.json');assert H(src/'audit_terms.csv')==a0['actual_upper_triangle_source_sha256']
 ids={int(v['index']):int(v['native']) for v in rows(w.src/'native_columns.csv')}
 for o in rows(src/'audit_terms.csv'):
  if o['metric']!='M':continue
  h=int(o['hour']);j,k=[int(t)-1 for t in o['id'].split('_')];n=int(o['index']);v=F(float(o['coefficient']))
  coeff=diagonal[h,j] if j==k else offdual[h,j,k]
  if coeff and v:
   if n:assert j==k;res[ids[n]]-=coeff*v
   else:bound-=coeff*v
 support=F(0);unbounded=[];nonzero=0
 for k,zeta in enumerate(res):
  if not zeta:continue
  nonzero+=1;endpoint=lo[k] if zeta>0 else hi[k]
  if np.isfinite(endpoint):support+=zeta*mod.exact(endpoint)
  else:unbounded.append(k)
 lower=(bound+support)*1048576
 rec=dict(status='EXACT_NATIVE_G0_COST_LOWER' if not unbounded else 'MISSING_FINITE_STATIONARITY_SUPPORT',reviewer='/root/math_r',round=ix,original_g0_defining_source_sha256=H(src/'audit_terms.csv'),physical_case_sha256=w.meta['case_sha256'],native_BASE_outer_sha256=H(ae),native_dual_sha256=H(dual),cut_count=len(omega),nonzero_PSD_dual_coordinates=int(sum(omega>0)),ledger_prefix_sha256=seed.hexdigest(),domain_history=hist,remaining_nonzero_stationarity_coordinates=nonzero,unbounded_coordinates=unbounded[:40],bound_numerator=str(lower.numerator) if not unbounded else None,bound_denominator=str(lower.denominator) if not unbounded else None,lower_original_EUR2025_annual_floor=int(math.floor(lower)) if not unbounded else None,source_code_sha256=H(__file__),proof='Use the stored nonnegative cut weights times their true dyadic v v^T as a PSD dual multiplier. Evaluate constant and variable parts of these exact affine M terms, independently of any rounded search-row coefficients or search RHS. Project ordinary BASE_outer row prices onto admissible signs, preserve actual original native objective and ordinary coefficients. Minimize every exact remaining stationarity residual on outward-inferred BASE_outer bounds. Each lower value therefore applies to the original 168-hour G0 model.')
 W(d/f'exact_dual_{ix}.json',rec);print(tag,ix,rec['lower_original_EUR2025_annual_floor'],flush=True)
if __name__=='__main__':run(sys.argv[1],int(sys.argv[2]))

