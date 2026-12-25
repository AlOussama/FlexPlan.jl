"""PSD-dual cost lower certificate. Stage A recomputes Lagrange support on domains derived without G2."""
import importlib.util
from fractions import Fraction as F
from functools import lru_cache
from g0_week import *
def module():
 p=G/'independent_outer_dual.py';assert H(p)=='5622314397172400e20366eb46d74b4129721c2350bf9752998ee9cf2e6f0e82'
 sp=importlib.util.spec_from_file_location('frozen_dual',p);m=importlib.util.module_from_spec(sp);sp.loader.exec_module(m);return m
def names(p):
 j=-1;d={}
 with p.open('rb') as fd:
  for l in fd:
   t=l.split()
   if not l[:1].isspace():
    if t[0]==b'COLUMNS':break
   elif t[0] in (b'G',b'L',b'E'):j+=1;d[t[1]]=j
 return d
def data(label):
 w=Week(label);dest=D/label;ref=G/(label+'_G2_outer');p=ref/'native.mps'
 cert=J(ref/'independent_outer_cost_bound.json');assert H(p)==cert['outer_sha256'] and H(ref/'lp_duals.npz')==cert['dual_sha256']
 m=module();A,b,se,lo,hi,c,co=m.parse(p,w.meta['variables']);dd=names(p);ids=np.zeros((168,37),int)
 for z in rows(w.base/'removed_g2_rows.csv'):ids[int(z['hour'])-1,int(z['id'])-1]=dd[z['mps_row'].encode()]
 assert len(set(ids.flat))==6216 and np.all(se[ids]!=0)
 # Excluding strength restrictions from every bound propagation is essential here.
 keep=np.full(len(b),True);keep[ids]=False
 hist=m.infer(A[keep],b[keep],se[keep],lo,hi)
 pi=np.load(ref/'lp_duals.npz')['Pi'].copy();pi[se*pi<0]=0
 y=np.abs(pi[ids]);assert np.all(np.isfinite(y))
 val=F(co);res=[F(z) for z in c]
 for j in np.flatnonzero(pi):
  l=m.exact(pi[j]);val+=l*m.exact(b[j])
  a,e=A.indptr[j:j+2]
  for k in range(a,e):res[A.indices[k]]-=l*m.exact(A.data[k])
 for k,v in enumerate(res):
  if v:
   u=lo[k] if v>0 else hi[k];assert np.isfinite(u);val+=v*m.exact(u)
 # Verify actual G2 normalizations, and keep bound maxima for all strength columns.
 Aeff=A[ids.ravel()].multiply(se[ids.ravel(),None]).tocsr()
 assert (Aeff!=w.A).nnz==0 and np.array_equal(-b[ids.ravel()]*se[ids.ravel()],w.const)
 sel=np.unique(Aeff.indices);box=np.maximum(np.abs(lo[sel]),np.abs(hi[sel]));assert np.isfinite(box).all()
 with (dest/'g0_dual_base_domain_data.npz').open('xb') as f:np.savez_compressed(f,cols=sel,xabs=box,y=y)
 ob=dict(outer_mps_sha256=H(p),numerical_dual_sha256=H(ref/'lp_duals.npz'),source_native_rational_z_num=str(val.numerator),source_native_rational_z_den=str(val.denominator),original_EUR_without_strength_correction=float(val*1048576),domain_inference_omits_all_strength_rows=len(ids.flat),domain_trace=hist,rows_three_way_match=6216,variable_bound_max_terms=len(sel),old_G2_EUR_floor=cert['exact_bound_EUR_floor'],domain_support_sha256=H(dest/'g0_dual_base_domain_data.npz'))
 W(dest/'g0_dual_stage_a.json',ob);print(label,'stage-A',ob['original_EUR_without_strength_correction'],len(sel),flush=True)
if __name__=='__main__':
 for label in sys.argv[1:] or ['LPAC','SOC']:data(label)

