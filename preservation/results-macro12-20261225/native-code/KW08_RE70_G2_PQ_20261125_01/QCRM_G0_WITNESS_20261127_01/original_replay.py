from pathlib import Path
import sys,math,numpy as np,json
here=Path(__file__).resolve().parent; r=here.parent; sys.path[0:0]=[str(r/'BASE_PAIR_20261126'),str(r/'G0_EIGEN_CUTS_20261127_01')]
import independent_base_point as qa
from g0_week import Week
model=r/'CONFIRMED_QBOX/QCRM_native';base=r/'QCRM_GOLD_PAIR_01/BASE';case=r/'CONFIRMED_QBOX/AC_CASE/case.json';res=here/sys.argv[1];native=np.load(res/'native_primal.npy',allow_pickle=False); o=qa.read(res/'outcome.json');assert o['native_primal_sha256']==qa.sha(res/'native_primal.npy') and o['primal_sha256']==qa.sha(res/'primal.csv')
check=dict(role='Candidate producer replay for independent reviewer',case_sha256=qa.sha(case),original_G2_sha256=qa.sha(model/'native.mps'),original_BASE_sha256=qa.sha(base/'native.mps'),outcome_sha256=qa.sha(res/'outcome.json'),primal_sha256=o['native_primal_sha256'],checker_sha256=qa.sha(Path(__file__)))
check['G2']=qa.evaluate_native(model/'native.mps',native,1048576);check['BASE']=qa.evaluate_native(base/'native.mps',native,1048576)
print('Native',check['G2'],flush=True)
maps={int(z['index']):int(z['native']) for z in qa.rows(model/'native_columns.csv')};jx={0:1.,**{i:native[k] for i,k in maps.items()}}
vals=qa.affine_metrics(model,jx);check['physical']=qa.physical_metrics(model,qa.read(case),jx,vals);check['source_objective']=vals['cost',0,'0'];check['G2_row_min']=min(value for (kind,h,i),value in vals.items() if kind=='G2')
w=Week('QCRM');check['G0_week']=w.stats(native)
with (res/'candidate_original_replay.json').open('x') as f:json.dump(check,f,indent=2,allow_nan=False)
print('Replay',check['source_objective'],check['physical']['quota_margin_MWh'],{k:v['value'] for k,v in check['physical']['largest_violations'].items()},check['G2_row_min'],check['G0_week']['minimum_G0_eigenvalue'])
