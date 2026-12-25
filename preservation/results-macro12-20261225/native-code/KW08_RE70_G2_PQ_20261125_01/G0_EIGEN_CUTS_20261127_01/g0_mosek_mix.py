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
 pr=J(src/'profile.json');assert pr['case']['case_sha256']==w.meta['case_sha256'] and pr['strength_method']=='G0' and pr['variables']==w.meta['variables']
 for a,b in zip(rows(src/'terminal_coordinates.csv'),rows(w.src/'terminal_coordinates.csv'),strict=True):assert a==b
 fs,fd=facts(src),facts(w.src);assert fs==fd,(fs.keys(),fd.keys())
 mp={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')};point=np.empty(len(mp));n=0
 for z in rows(src/'primal.csv'):
  j=int(z['index']);n+=1;assert j==n;point[mp[j]]=float(z['value'])
 assert n==len(mp)
 _,guide=w.parents()
 for t in ([0.001] if len(sys.argv)<3 else [float(sys.argv[2])]):
  out=D/'SOC'/('direct_sdp_'+stage+'_mix_'+str(t).replace('.','p'));out.mkdir(exist_ok=False)
  x=(1-t)*point+t*guide
  with (out/'native_primal.npy').open('xb') as f:np.save(f,x)
  W(out/'mix_binding.json',dict(source_case_sha256=w.meta['case_sha256'],source_primary_primal_sha256=H(src/'primal.csv'),axis_sha256=H(w.src/'native_columns.csv'),source_terminal_SHA=H(src/'terminal_coordinates.csv'),target_terminal_SHA=H(w.src/'terminal_coordinates.csv'),common_original_cost_P_Q_energy_full_terms=fs,source_PowerModels=pr['power_models_version'],target_PowerModels='0.21.7',guide_sha256=H(G/'SOC_G2_polished/native_primal.npy'),guide_fraction=t,unqualified_source_cost_statistics=w.stats(point),new_primal_sha256=H(out/'native_primal.npy'),review_code_sha256=H(__file__)))
  print(str(out),flush=True)
if __name__=='__main__':go(sys.argv[1])

