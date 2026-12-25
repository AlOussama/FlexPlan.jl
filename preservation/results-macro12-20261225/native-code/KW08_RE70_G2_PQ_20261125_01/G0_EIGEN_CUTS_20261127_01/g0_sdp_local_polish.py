from g0_week import *
from g0_dual_domain import module
from collections import Counter
import scipy.sparse as sp
from scipy.optimize import linprog
from datetime import datetime,timezone
def go(stage):
 w=Week('SOC');pa=D/'SOC'/('direct_sdp_'+stage+'_mix_0p001');x=np.load(pa/'native_primal.npy');binput=G/'SOC_BASE_outer/native.mps'
 A,b,s,lo,hi,c,co=module().parse(binput,len(x));A=A.tocsr()
 # Exclude all power-flow and all terminal dispatch axes from the correction.
 mp={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')}
 frozen=np.zeros(len(x),bool);frozen[len(mp):]=True
 for z in rows(w.src/'terminal_coordinates.csv'):
  for k in ['p_index','q_index']:frozen[mp[int(z[k])]]=True
 with (w.base/'native.mps').open('rb') as fd:
  for l in fd:
   t=l.split()
   if not l[:1].isspace():sec=t[0];continue
   if sec==b'QCMATRIX':
    for k in t[:-1:2]:frozen[int(k[1:])]=True
   if sec==b'COLUMNS' and b'qc' in l:frozen[int(t[0][1:])]=True
 # All equalities with network bridge variables are frozen on all their defining original primary coordinates.
 extra=np.flatnonzero(frozen & (np.arange(len(x))>=len(mp)))
 er=np.flatnonzero((A[:,extra].getnnz(axis=1)>0)&(s==0))
 frozen[A[er].indices]=True
 residual=A@x-b
 violation=np.where(s==0,abs(residual),np.maximum(0,-s*residual))
 err=np.flatnonzero(violation>3e-7);nz=np.flatnonzero(violation>1e-6)
 print('diagnostic',len(nz),float(violation.max()),'near',len(err),flush=True)
 pattern=Counter()
 for j in nz:
  l,u=A.indptr[j:j+2];ix=A.indices[l:u];pattern[(int(s[j]),len(ix),int(sum(~frozen[ix])))]+=1
 print(pattern,flush=True)
 # Local phase-I restricted LP only. It may modify eligible non-terminal and non-network variables.
 chosen=np.zeros(len(x),bool);chosen[A[err].indices]=True;chosen[frozen]=False
 target=2e-8;sol=None;history=[]
 for rr in range(5):
  ids=np.flatnonzero(chosen);M=A[:,ids].tocsr();touched=np.flatnonzero(np.diff(M.indptr)>0)
  print('local round',rr,len(ids),len(touched),flush=True)
  left=np.setdiff1d(nz,touched)
  if len(left):print('no moving columns on violated rows',[(int(j),violation[j]) for j in left[:10]],flush=True)
  act=M[touched];se=s[touched];rh=-residual[touched]
  # Use signed 2-sided strips for equalities and conservative row signs for inequalities.
  eq=se==0;ub=sp.vstack([act[eq],-act[eq],act[~eq].multiply(-se[~eq,None])],format='csr');br=np.r_[rh[eq]+target,-rh[eq]+target,-rh[~eq]*se[~eq]+target]
  boxlo=np.maximum(-.025,lo[ids]-x[ids]-target);boxhi=np.minimum(.025,hi[ids]-x[ids]+target)
  # One epigraph measuring maximum absolute repair; the physical annual objective remains an original replay metric.
  ub2=sp.hstack([ub,sp.csr_matrix((ub.shape[0],1))]);eye=sp.eye(len(ids),format='csr');ones=sp.csr_matrix(-np.ones((len(ids),1)))
  ub2=sp.vstack([ub2,sp.hstack([eye,ones]),sp.hstack([-eye,ones])],format='csr');br=np.r_[br,np.zeros(2*len(ids))]
  lp=linprog(np.r_[np.zeros(len(ids)),1.],A_ub=ub2,b_ub=br,bounds=list(zip(boxlo,boxhi))+[(0,.025)],method='highs',options={'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9})
  history.append(dict(iteration=rr+1,cols=len(ids),rows=len(touched),unaffected_original_violations=len(left),status=lp.message))
  if lp.success and not len(left):
   sol=x.copy();sol[ids]+=lp.x[:-1];print('repair max',lp.x[-1],w.stats(sol)['minimum_G0_eigenvalue'],flush=True);break
  # Propagate to neighbors of the violated rows only through active original constraints.
  active=touched[(np.abs(residual[touched])<.005)|(violation[touched]>target)]
  chosen[A[active].indices]=True;chosen[frozen]=False
  if len(np.flatnonzero(chosen))>65000:break
 out=D/'SOC'/('direct_sdp_'+stage+'_local_polish');out.mkdir(exist_ok=False)
 if sol is not None:
  with (out/'native_primal.npy').open('xb') as fd:np.save(fd,sol)
 rec=dict(status='CANDIDATE_FOR_FULL_ORIGINAL_REPLAY' if sol is not None else 'NO_LOCALLY_POLISHED_POINT',input_sha256=H(pa/'native_primal.npy'),program_sha256=H(__file__),correction_matrix_sha256=H(binput),initial_affine_violation_max=float(max(violation)),initial_affine_failing_count=len(nz),initial_violation_patterns=str(pattern),history=history)
 if sol is not None:rec.update(native_primal_sha256=H(out/'native_primal.npy'),modified_count=int(sum(sol!=x)),maximum_adjustment=float(np.max(abs(sol-x))),reconstructed_G0=w.stats(sol))
 W(out/'polish.json',rec)
if __name__=='__main__':go(sys.argv[1])

