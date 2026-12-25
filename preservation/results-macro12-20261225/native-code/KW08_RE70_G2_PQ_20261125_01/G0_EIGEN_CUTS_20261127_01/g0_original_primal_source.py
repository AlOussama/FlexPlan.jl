"""Rebuild every original upper-triangle G0 expression from a canonical PM0.21.7 ledger."""
from g0_week import *
from collections import defaultdict
from datetime import datetime, timezone
def run(tag):
 w=Week(tag);name={'LPAC':'LPAC','SOC':'SOC-WR','QCRM':'QCRM'}[tag]
 root=R/'DIRECT_GSCR_PM0217_01'/(name+'_G3');src=root/'audit_terms.csv';prof=J(root/'profile.json')
 assert prof['power_models_version']=='0.21.7' and prof['case']['case_sha256']==w.meta['case_sha256']
 axis={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')}
 cases=([('G0',D/tag/'gfm_reclassification/native_primal.npy'),('BASE',G/('LPAC_BASE_polished' if tag=='LPAC' else 'SOC_BASE_mix')/'native_primal.npy'),('G2',G/(tag+'_G2_polished')/'native_primal.npy')] if tag!='QCRM' else [('G0',R/'QCRM_G0_WITNESS_20261127_01/flat_network_cost/native_primal.npy')])
 x=[np.load(p) for _,p in cases]; terms=defaultdict(list);ncon=0;nvar=0
 for z in rows(src):
  if z['metric']!='M':continue
  i,j=[int(t)-1 for t in z['id'].split('_')];h=int(z['hour'])-1;k=int(z['index']);a=float(z['coefficient']);assert i<=j and 0<=h<168
  if k:nvar+=1;k=axis[k]
  else:ncon+=1;k=-1
  terms[h,i,j].append((k,a))
 assert ncon==len(terms)==118104 and nvar==67796 and all(sum(k<0 for k,a in t)==1 for t in terms.values())
 checks={}
 for (key,p),point in zip(cases,x,strict=True):
  M=np.zeros((168,37,37))
  for (h,i,j),t in terms.items():
   a=math.fsum(aa if k<0 else float(point[k])*aa for k,aa in t);M[h,i,j]=M[h,j,i]=a
  old=w.mats(point);err=float(np.max(np.abs(M-old)));ev=np.linalg.eigvalsh(M)[:,0];crit=float(min(ev))
  assert err<2e-8
  checks[key]=dict(native_primal_sha256=H(p),minimum_G0=crit,worst_hour=int(np.argmin(ev))+1,failed_hours=int(sum(ev < -1e-6)),max_original_source_vs_Mr_reconstruction=err,all_hourly_eigenvalues=ev.tolist())
 out=dict(scope='All archived native matrix entries explicitly evaluated by their constant and variable terms on the same original primal axes.',timestamp=datetime.now(timezone.utc).isoformat(),PowerModels='0.21.7',case_sha256=w.meta['case_sha256'],terms_sha256=H(src),source_ledger_sha256=H(w.src/'native_columns.csv'),source_code_sha256=H(__file__),constants=ncon,native_terms=nvar,points=checks)
 folder=D/tag;folder.mkdir(exist_ok=True);W(folder/'original_G0_primal_PM0217.json',out);print(tag,[(k,z['minimum_G0'],z['failed_hours'],z['max_original_source_vs_Mr_reconstruction']) for k,z in checks.items()])
if __name__=='__main__':run(sys.argv[1])

