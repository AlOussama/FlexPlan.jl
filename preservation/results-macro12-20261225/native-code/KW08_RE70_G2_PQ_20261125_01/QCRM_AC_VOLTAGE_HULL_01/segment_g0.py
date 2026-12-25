"""Find the least-cost point on a segment between two admissible original QCRM vectors."""
from pathlib import Path
import numpy as np
import sys,csv,math,json,hashlib
D=Path(__file__).resolve().parent;R=D.parent
sys.path.insert(0,str(R/'G0_EIGEN_CUTS_20261127_01'))
from g0_week import Week,H,J,W,rows
def run():
 base,safe=(Path(z) for z in sys.argv[1:3])
 dst=D/sys.argv[3]
 w=Week('QCRM');a,b=(np.load(p/'native_primal.npy',allow_pickle=False) for p in (base,safe))
 pins=[H(p/'native_primal.npy') for p in (base,safe)]
 assert pins==[J(p/'outcome.json')['native_primal_sha256'] for p in (base,safe)]
 ma,mb=w.mats(a),w.mats(b);target=1e-8
 def e(t):
  return np.linalg.eigvalsh(ma+t*(mb-ma))[:,0].min()
 assert e(1)>=target
 assert w.stats(a)['original_cost_EUR']<w.stats(b)['original_cost_EUR']
 lo=0.;hi=1.
 if e(0)>=target:hi=0.
 else:
  for _ in range(48):
   mid=(lo+hi)/2
   if e(mid)>=target:hi=mid
   else:lo=mid
  hi=min(1.,hi+1e-7)
 z=a+hi*(b-a);g=w.stats(z)
 assert g['minimum_G0_eigenvalue']>=target
 dst.mkdir(exist_ok=False)
 with (dst/'native_primal.npy').open('xb') as f:np.save(f,z,allow_pickle=False)
 with (dst/'primal.csv').open('x',newline='') as fo:
  wr=csv.writer(fo);wr.writerow(['index','value'])
  for q in rows(w.src/'native_columns.csv'):wr.writerow([q['index'],z[int(q['native'])]])
 o=dict(method='affine interpolation of source vectors and 168 complete minimum G0 eigenvalue checks',source_dirs=[str(p) for p in (base,safe)],source_sha256=pins,segment_fraction_G2=hi,case_sha256=w.meta['case_sha256'],checker_sha256=H(__file__),native_primal_sha256=H(dst/'native_primal.npy'),primal_sha256=H(dst/'primal.csv'),annualized_EUR2025=g['original_cost_EUR'],minimum_G0_eigenvalue=g['minimum_G0_eigenvalue'],base_minimum_eigenvalue=float(e(0)),safe_minimum_eigenvalue=float(e(1)))
 W(dst/'outcome.json',o);print(o)
if __name__=='__main__':run()
