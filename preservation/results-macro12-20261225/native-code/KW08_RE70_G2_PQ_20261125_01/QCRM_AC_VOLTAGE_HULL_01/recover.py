from pathlib import Path
import csv,json,hashlib,shutil
import numpy as np
D=Path(__file__).resolve().parent;R=D.parent
def h(p):
 with p.open('rb') as fh:return hashlib.file_digest(fh,'sha256').hexdigest()
def j(p):return json.loads(p.read_bytes())
orig=j(R/'CONFIRMED_QBOX/QCRM_native/export.json')
q=D/'solve';s=D/'candidate';s.mkdir(exist_ok=False)
o=j(q/'outcome.json');P=q/'native_primal.npy';assert o['native_primal_sha256']==h(P)
x=np.load(P,allow_pickle=False);n=orig['variables']
assert len(x)==j(D/'model/export.json')['variables'] and np.isfinite(x).all()
with (s/'native_primal.npy').open('xb') as f:np.save(f,x[:n],allow_pickle=False)
shutil.copyfile(q/'primal.csv',s/'primal.csv')
o.update(search_outcome_sha256=h(q/'outcome.json'),search_point_sha256=h(P),native_primal_sha256=h(s/'native_primal.npy'),source_original_variables=n,point_recovery='remove appended hull weights, retain all original native coordinates in exact order',original_G2_mps_sha256=orig['native_mps_sha256'],search_objective_scope='upper candidate for original models only after original-coordinate replay')
assert o['primal_sha256']==h(s/'primal.csv')
(s/'outcome.json').write_text(json.dumps(o,indent=2,allow_nan=False));print('POINT',s,o['native_primal_sha256'],o['annualized_EUR2025'],flush=True)
