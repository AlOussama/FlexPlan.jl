"""Check every serialized GOLD outcome after its producer finishes, using original data."""
from pathlib import Path
import json,sys,time
import independent_gold_cap_soc as q
G=q.G
names=sys.argv[1:] or ['SOC_G2_budget_witness']
models={}
def identify(name,h):
    form,mode,old,expected=q.reference(name)
    candidates=[G/(name+'_model'),G/(name.removesuffix('_cap').removesuffix('_budget_witness')+'_model'),G/(form+'_model'),q.B/'SOC-WR_angle_scaled',expected]
    for p in candidates:
        if (p/'export.json').exists() and q.read(p/'export.json')['native_mps_sha256']==h:
            return p
    raise RuntimeError((name,h,candidates))
def review(name):
    d=G/name
    if not (d/'outcome.json').exists():return False
    raw=q.read(d/'outcome.json')
    if not (d/'independent_model.json').exists():q.model_review(name,identify(name,raw['mps_sha256']))
    if not(d/'independent_outcome_review.json').exists(): q.point(name)
    return True
def run():
    stop=time.monotonic()+50.
    done=set()
    while True:
        for name in names:
            if name not in done and review(name):done.add(name)
        if len(done)==len(names) or time.monotonic()>=stop: break
        time.sleep(min(5.,max(0.,stop-time.monotonic())))
    print('completed',sorted(done),flush=True)
if __name__=='__main__':run()

