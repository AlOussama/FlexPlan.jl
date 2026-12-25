"""Small redispatch for a strict renewable-share margin, using only original affine terms."""
import csv,json,sys
from pathlib import Path
from collections import defaultdict
import numpy as np
from scipy.optimize import linprog
from scipy.sparse import vstack,csr_matrix
D=Path(__file__).resolve().parent;R=D.parent;sys.path.insert(0,str(R/'G0_EIGEN_CUTS_20261127_01'))
from g0_week import Week,H,J,W,rows
from g0_dual_domain import module
S=R/'CONFIRMED_QBOX/QCRM_native'
def run():
 src=Path(sys.argv[1]);dst=D/sys.argv[2];x=np.load(src/'native_primal.npy',allow_pickle=False)
 assert H(src/'native_primal.npy')==J(src/'outcome.json')['native_primal_sha256'];w=Week('QCRM')
 flat=R/'QCRM_G0_WITNESS_20261127_01/flat_network_model';sur=flat/'native.mps';assert H(sur)==J(flat/'export.json')['native_mps_sha256']
 m=module();A,b,s,lo,hi,c,co=m.parse(sur,len(x))
 mp={int(z['index']):int(z['native']) for z in rows(S/'native_columns.csv')}
 idx=set();wf=np.zeros(len(x)); fixed={};I=set(range(1,169))
 for z in rows(S/'terminal_coordinates.csv'):
  if z['type'] in ('added','gen') and int(z['hour']) in I:
   idx.add(mp[int(z['p_index'])])
   if z['type']=='added':idx.add(mp[int(z['online_index'])])
 for z in rows(S/'audit_terms.csv'):
  if z['metric']=='wind_pv':
   k=int(z['index']);a=float(z['coefficient'])
   if k:wf[mp[k]]+=a
   else:assert a==0.
 ids=np.array(sorted(idx));mask=np.flatnonzero(np.diff(A[:,ids].indptr)>0);Am=A[mask][:,ids];sm=s[mask];rhs=b[mask]-A[mask]@x;cu=w.cost[ids]
 # All constraints involving a movable coordinate must be affine in the source.
 with (S/'native.mps').open('rb') as f:
  for raw in f:
   k=raw.split()
   if not raw.startswith(b' '):sec=k[0]
   elif sec==b'COLUMNS' and k[1].startswith(b'qc'):assert int(k[0][1:]) not in idx
   elif sec==b'QCMATRIX':assert int(k[0][1:]) not in idx and int(k[1][1:]) not in idx
 w0=float(wf@x);load=J(S/'export.json')['demand_MWh'];need=.7*load+120-w0
 # Small limits keep the witness local. Positive/negative operating changes stay directly bounded.
 lx=np.maximum(lo[ids]-x[ids],-2.0);ux=np.minimum(hi[ids]-x[ids],2.0)
 for k in range(len(lx)):
  if lx[k]>ux[k] and lx[k]-ux[k]<1e-7:lx[k]=ux[k]
 aa=Am[sm!=0].multiply((-sm[sm!=0])[:,None]).tocsr();bb=-sm[sm!=0]*rhs[sm!=0]+1e-10
 aa=vstack((aa,csr_matrix(-wf[ids][None,:])),format='csr');bb=np.r_[bb,-need]
 ee=Am[sm==0];dd=rhs[sm==0]
 opt=linprog(cu/1e6,A_ub=aa,b_ub=bb,A_eq=ee,b_eq=dd,bounds=list(zip(lx,ux)),method='highs',options={'threads':1,'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9})
 dst.mkdir(exist_ok=False)
 if not opt.success:
  W(dst/'search.json',dict(status=opt.message,variables=len(ids),rows=len(mask),parent_sha256=H(src/'native_primal.npy')));print(opt.message);return
 y=x.copy();y[ids]+=opt.x
 with (dst/'native_primal.npy').open('xb') as fh:np.save(fh,y,allow_pickle=False)
 with (dst/'primal.csv').open('x',newline='') as fo:
  wr=csv.writer(fo);wr.writerow(['index','value'])
  for t,k in mp.items():wr.writerow([t,y[k]])
 rec=dict(scope='original QCRM-G2 affine generator/renewable-portfolio redispatch at fixed voltage; original physical replay required',case_sha256=w.meta['case_sha256'],parent_sha256=H(src/'native_primal.npy'),native_primal_sha256=H(dst/'native_primal.npy'),primal_sha256=H(dst/'primal.csv'),requested_margin_MWh=120.,reconstructed_quota_margin_MWh=float(wf@y-.7*load),bounded_variables=len(ids),changed_variables=int(np.count_nonzero(opt.x)),active_original_rows=len(mask),annualized_EUR2025=w.stats(y)['original_cost_EUR'],minimum_G0_eigenvalue=w.stats(y)['minimum_G0_eigenvalue'],source_checker_sha256=H(Path(__file__)))
 W(dst/'outcome.json',rec);print(rec,flush=True)
if __name__=='__main__':run()
