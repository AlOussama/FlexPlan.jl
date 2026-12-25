import pathlib,sys,json,csv,hashlib,numpy as np
p=pathlib.Path(sys.argv[1]);r=p.parent;out=p/'strict_100MWh_margin';out.mkdir(exist_ok=False)
def h(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def get(name):
 d=p/name; f=d/'native_primal.npy'; o=json.loads((d/'outcome.json').read_bytes());assert h(f)==o['native_primal_sha256'];return np.load(f),o
a,pa=get('flat_reserve_with_capacity');b,pb=get('nominal_g2_cost');assert pa['case_sha256']==pb['case_sha256'];t=7/512;x=(1-t)*a+t*b
np.save(out/'native_primal.npy',x)
src=r/'CONFIRMED_QBOX/QCRM_native'
with (out/'primal.csv').open('w',newline='') as f,(src/'native_columns.csv').open() as n:
 w=csv.writer(f);w.writerow(['index','value']);w.writerows((z['index'],x[int(z['native'])]) for z in csv.DictReader(n))
o=dict(termination='ANALYTIC_CONVEX_COMBINATION',result_count=1,case_sha256=pa['case_sha256'],mps_sha256=h(src/'native.mps'),native_primal_sha256=h(out/'native_primal.npy'),primal_sha256=h(out/'primal.csv'),source_primals=[pa['native_primal_sha256'],pb['native_primal_sha256']],source_weights=[1-t,t]);(out/'outcome.json').write_text(json.dumps(o,indent=2));print(o,flush=True)
