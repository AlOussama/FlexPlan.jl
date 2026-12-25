"""Direct 37-investment subproblem on original affine rows with full 168-hour eigenvector separation."""
from pathlib import Path
import sys,csv
MY=Path(__file__).resolve().parent
source=MY.parent/'G0_EIGEN_CUTS_20261127_01'
sys.path.insert(0,str(source))
from g0_week import *
def publish(folder,x,w,rec):
 folder.mkdir(exist_ok=False)
 p=folder/'native_primal.npy'
 with p.open('xb') as f:np.save(f,x,allow_pickle=False)
 with (folder/'primal.csv').open('x',newline='') as f:
  wr=csv.writer(f);wr.writerow(['index','value'])
  for z in rows(w.src/'native_columns.csv'):wr.writerow([z['index'],x[int(z['native'])]])
 W(folder/'outcome.json',dict(**rec,stats=w.stats(x),annualized_EUR2025=w.stats(x)['original_cost_EUR'],native_primal_sha256=H(p),primal_sha256=H(folder/'primal.csv'),checker_sha256=H(__file__)))
from g0_dual_domain import module
from collections import defaultdict
from scipy.optimize import linprog
from scipy.sparse import coo_matrix,vstack
def go(label):
 w=Week(label);parent=MY/'candidate/native_primal.npy';x=np.load(parent,allow_pickle=False);assert J(parent.parent/'outcome.json')['native_primal_sha256']==H(parent);o=MY/'pair_G0'
 native=w.base/'native.mps';sur=MY/'base_original_affine.mps';m=module();n=len(x)
 A,b,s,lo,hi,c,co=m.parse(sur,n);AT=A.tocsc()
 d=J(C/'AC_CASE/case.json');dev=d['nw']['1']['storage']
 devices={key:z for key,z in dev.items() if z.get('source_class') in ('GFM','GFL') and z.get('carrier') in ('BESS-GFM','battery')};assert len(devices)==74
 rr={v:k for k,v in enumerate(d['paper_a_network']['retained_physical_buses'])}
 pmap={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')}
 groups=defaultdict(dict);count=121
 for z in rows(w.src/'terminal_coordinates.csv'):
  if z['type']!='storage' or z['id'] not in devices:continue
  i=z['id'];h=int(z['hour'])-1;a=pmap[int(z['online_index'])];p=pmap[int(z['p_index'])]
  assert pmap[int(z['q_index'])]==p+count
  candidates=[]
  for j in AT.indices[AT.indptr[a]:AT.indptr[a+1]]:
   l,u=A.indptr[j:j+2];cols=A.indices[l:u];v=A.data[l:u]
   if u-l!=2 or b[j]!=0 or not s[j]:continue
   di={int(k):float(zz)*s[j] for k,zz in zip(cols,v)}
   if di.get(a)==-1 and set(di.values())=={-1.,1.}:candidates.append(next(k for k,zz in di.items() if zz==1))
  assert len(candidates)==1
  loc=tuple(p+k*count for k in range(6))+(a,candidates[0])
  groups[rr[devices[i]['region_id']],h][devices[i]['source_class']]=loc
 del AT
 terms={};lower=np.zeros(37);upper=np.ones(37);eps=1e-10
 for (k,h),z in groups.items():
  for ori,tar in zip(z['GFM'],z['GFL']):
   key=(ori,tar);v=x[ori]
   if key in terms:assert terms[key]==(k,v)
   else:terms[key]=(k,v)
 ids=[];ks=[];vv=[]
 for (j,i),(k,v) in terms.items():
  for idx,cj in [(j,-v),(i,v)]:
   ids.append(idx);ks.append(k);vv.append(cj)
   if cj>0:
    upper[k]=min(upper[k],(hi[idx]+eps-x[idx])/cj);lower[k]=max(lower[k],(lo[idx]-eps-x[idx])/cj)
   elif cj<0:
    lower[k]=max(lower[k],(hi[idx]+eps-x[idx])/cj);upper[k]=min(upper[k],(lo[idx]-eps-x[idx])/cj)
 assert len(set(ids))==len(ids) and (upper>=lower).all()
 x0=x.copy();T=coo_matrix((vv,(ids,ks)),shape=(n,37)).tocsr();T.eliminate_zeros()
 # Verify every QC quadratic and affine coordinate is held fixed in original case.
 fr=set(ids);fixed_q_rows=set();qc_n=0;records=0
 with native.open('rb') as fd:
  for line in fd:
   t=line.split()
   if not line[:1].isspace():
    sec=t[0]
    if sec==b'QCMATRIX':qc_n+=1
    continue
   if sec==b'COLUMNS' and b'qc' in line:assert int(t[0][1:]) not in fr
   if sec==b'QCMATRIX':
    assert int(t[0][1:]) not in fr and int(t[1][1:]) not in fr;records+=1
 assert qc_n==41160
 a1=A@T;a1.eliminate_zeros();mask=np.flatnonzero(np.diff(a1.indptr)>0)
 Mlin=a1[mask];sense=s[mask];rhs=b[mask]-A[mask]@x0
 # Reduction is exact on the parameterized affine subspace. Immutable residuals are replayed in full at the end.
 AA=Mlin[sense!=0].multiply((-sense[sense!=0])[:,None]).tocsr();bb=-sense[sense!=0]*rhs[sense!=0]
 E=Mlin[sense==0];d=rhs[sense==0]
 # A search allowance handles the finite accepted parent; the complete original case is subsequently audited.
 Eq0=E;ubold=AA; AA=vstack([AA,Eq0,-Eq0],format='csr');bb=np.r_[bb,d,-d]+1e-9;E=csr_matrix((0,37));d=np.empty(0)
 cT=np.asarray(T.T@w.cost).ravel();assert max(cT)<=1e-3
 matref=w.mats(x0);diff=(w.A@T).toarray().reshape(168,37,37)/w.r[None,:,None]
 assert np.max(abs(diff-np.einsum('hii,ij->hij',diff,np.eye(37))))<1e-9
 g=np.diagonal(diff,axis1=1,axis2=2)
 assert np.max(g)<=1e-8
 seen=set();lower0,upper0=lower,upper;cut=[];br=[];opt=None;history=[]
 def add(vec,h):
  # Absolute store-conditioning is independent of truth of v' M v>=0; round eigenvector only.
  v0=np.rint(vec*(2**22)).astype('i8');v=v0/(2**22);key=(h,tuple(np.abs(v0)))
  if key in seen:return
  seen.add(key);cut.append(-g[h]*v*v);br.append(float(v@matref[h]@v)) 
 for h in range(168):
  for i in range(37):
   v=np.zeros(37);v[i]=1.;add(v,h)
 raw=linprog(cT/1e6,A_ub=AA,b_ub=bb,bounds=list(zip(lower,upper)),method='highs',options={'threads':1,'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9})
 assert raw.success,raw.message
 publish(MY/'pair_BASE',x0+T@raw.x,w,dict(scope='BASE on unchanged original QCRM network, all 37 paired storage transfers',case_sha256=w.meta['case_sha256'],parent_sha256=H(parent),native_BASE_sha256=H(native)))
 for it in range(60):
  ub=vstack((AA,csr_matrix(np.asarray(cut))),format='csr');bub=np.r_[bb,br]
  res=linprog(cT/1e6,A_ub=ub,b_ub=bub,A_eq=E if E.shape[0] else None,b_eq=d if E.shape[0] else None,bounds=list(zip(lower,upper)),method='highs',options={'threads':1,'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9})
  if not res.success:print(label,res.message,flush=True);break
  dx=res.x;y=x0+T@dx;M=w.mats(y);ev,V=np.linalg.eigh(M);tiny=ev[:,0]
  history.append([it+1,len(cut),float(w.cost@y+w.co),float(tiny.min()),int(sum(tiny< -1e-6))])
  if it%4==0:print(label,history[-1],flush=True)
  if tiny.min()>=-1e-7:opt=y;break
  old=len(seen)
  for h,j in zip(*np.where(ev< -5e-8)):add(V[h,:,j],h)
  if len(seen)==old:break
 if opt is None and history:
  # Construct an upper candidate by mixing with the same fixed-dispatch GFM-at-installed reference.
  assert np.min(np.linalg.eigvalsh(matref)[:,0])>=-1e-7
  l,u=0.,1.
  for _ in range(45):
   a=(l+u)/2
   if np.min(np.linalg.eigvalsh((1-a)*M+a*matref)[:,0])>=-2e-8:u=a
   else:l=a
  opt=y+min(1.,u+1e-7)*(x0-y)
 rec=dict(subspace='37 regional reclassifications of GFM-battery investment and its complete identical-physics P/Q/energy/charge/discharge trajectory into GFL; all other decisions frozen',free_native_coordinates=len(ids),reduced_variables=37,active_original_affine_rows=len(mask),all_original_quadratics_fixed=qc_n,QC_term_checks=records,case_sha256=w.meta['case_sha256'],original_mps_sha256=H(native),reference_point_sha256=H(parent),bounds_provenance=H(sur),optimizer='scipy.optimize.linprog HiGHS with 168-hour Rayleigh separation',history=history)
 assert opt is not None
 # Guard the boundary with strictly positive complete-matrix eigenvalue.
 mm=w.mats(opt);m0=w.mats(x0)
 if np.linalg.eigvalsh(mm)[:,0].min()<1e-8:
  assert np.linalg.eigvalsh(m0)[:,0].min()>1e-8
  left,right=0.,1.
  for _ in range(50):
   t=(left+right)/2
   if np.linalg.eigvalsh(mm+t*(m0-mm))[:,0].min()>1e-8:right=t
   else:left=t
  t=min(1.,right+1e-7);opt=opt+t*(x0-opt);rec['return_fraction_to_positive_parent']=t
 publish(o,opt,w,rec)
 print('G0',w.stats(opt)['original_cost_EUR'],w.stats(opt)['minimum_G0_eigenvalue'],flush=True)
if __name__=='__main__':go('QCRM')
