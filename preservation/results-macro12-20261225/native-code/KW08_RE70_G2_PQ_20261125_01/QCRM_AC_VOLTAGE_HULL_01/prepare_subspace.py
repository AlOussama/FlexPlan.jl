from pathlib import Path
import hashlib,json
D=Path(__file__).resolve().parent;R=D.parent
def h(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
src=R/'G0_EIGEN_CUTS_20261127_01/g0_battery_pair.py';original=R/'QCRM_GOLD_PAIR_01/BASE/native.mps';export=json.loads((original.parent/'export.json').read_bytes())
assert export['native_mps_sha256']==h(original)
sur=D/'base_original_affine.mps'
with original.open('rb') as f,sur.open('xb') as g:
 for line in f:
  if line.startswith(b'QCMATRIX'):break
  g.write(line)
 else:raise ValueError('Missing original QCMATRIX')
 g.write(b'ENDATA\n')
s=src.read_text()
def edit(a,b):
 global s
 assert s.count(a)==1,a
 s=s.replace(a,b)
edit('from g0_week import *',"""from pathlib import Path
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
 W(folder/'outcome.json',dict(**rec,stats=w.stats(x),annualized_EUR2025=w.stats(x)['original_cost_EUR'],native_primal_sha256=H(p),primal_sha256=H(folder/'primal.csv'),checker_sha256=H(__file__)))""")
edit("w=Week(label);_,x=w.parents();x=x.copy();o=D/label/'gfm_reclassification';o.mkdir(exist_ok=False)","w=Week(label);parent=MY/'candidate/native_primal.npy';x=np.load(parent,allow_pickle=False);assert J(parent.parent/'outcome.json')['native_primal_sha256']==H(parent);o=MY/'pair_G0'")
edit("sur=G/(label+'_BASE_outer')/'native.mps'","sur=MY/'base_original_affine.mps'")
edit("assert qc_n==26208","assert qc_n==41160")
edit(" for it in range(60):",""" raw=linprog(cT/1e6,A_ub=AA,b_ub=bb,bounds=list(zip(lower,upper)),method='highs',options={'threads':1,'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9})
 assert raw.success,raw.message
 publish(MY/'pair_BASE',x0+T@raw.x,w,dict(scope='BASE on unchanged original QCRM network, all 37 paired storage transfers',case_sha256=w.meta['case_sha256'],parent_sha256=H(parent),native_BASE_sha256=H(native)))
 for it in range(60):""")
edit("options={'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9}","options={'threads':1,'primal_feasibility_tolerance':1e-9,'dual_feasibility_tolerance':1e-9}")
edit("reference_point_sha256=H(G/(label+'_G2_polished')/'native_primal.npy')","reference_point_sha256=H(parent)")
a=s.index(' if opt is not None:');b=s.index("if __name__=='__main__':",a)
s=s[:a]+""" assert opt is not None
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
"""
p=D/'qcrm_battery_subspace.py';p.write_text(s,encoding='utf-8')
(D/'subspace_provenance.json').write_text(json.dumps(dict(original_affine_source_sha256=h(original),affine_prefix_sha256=h(sur),method_parent_sha256=h(src),qcrm_worker_sha256=h(p),case_sha256=export['case_sha256'],original_quadratic_rows=41160),indent=2))
print('subspace ready',h(p),h(sur))
