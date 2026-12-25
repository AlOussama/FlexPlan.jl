"""Compare transformed bounds or scaled signed angle rows against the original BASE model."""
import collections, csv, hashlib, itertools, json, math, sys
from pathlib import Path
import numpy as np
B=Path(__file__).resolve().parent
def sha(p):
    with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def dump(path, record):
    record.update(reviewer='/root/qa_week',reviewer_code_sha256=sha(Path(__file__)))
    with path.open('x') as f: json.dump(record,f,indent=2,allow_nan=False)
    print(path,sha(path))
def voltage(folder,anchor):
    d=B/folder
    data=json.loads((d/'outcome.json').read_bytes())
    report=json.loads((d/'independent_outcome_review.json').read_bytes())
    p=Path(json.loads((d/'independent_model.json').read_bytes())['input_dir'])/'native.mps'
    x=np.load(d/'native_primal.npy')
    y=np.load(anchor/'native_primal.npy')
    assert sha(anchor/'native_primal.npy')==data['restricted_witness_search']['reference_sha256']
    assert len(y)==len(x) and sha(p)==data['mps_sha256']
    low=np.zeros(len(x)); high=np.full(len(x),np.inf); angles=set(); sec=b''
    with p.open('rb') as f:
        for line in f:
            if not line.startswith(b' '):
                sec=line.split()[0]
            elif sec==b'BOUNDS':
                t,_,v,*val=line.split(); j=int(v[1:]); z=float(val[0]) if val else 0
                if t in [b'FR',b'MI']: low[j]=-np.inf
                if t in [b'LO',b'FX']: low[j]=z
                if t in [b'UP',b'FX']: high[j]=z
                assert t in [b'FR',b'MI',b'LO',b'FX',b'UP',b'PL']
    ub=(high==1.05**2)
    w=ub & (low==0.95**2)
    wr=ub & np.isclose(low,.95**2*math.cos(math.pi/2),rtol=1e-14,atol=0)
    wi=ub & (low==-1.05**2)
    mask=w|wr|wi
    assert (np.count_nonzero(w),np.count_nonzero(wr),np.count_nonzero(wi))==(6216,8736,8736)
    expect=.9999*np.clip(y,low,high)+.0001*(w|wr)
    err=float(np.max(np.abs(x[mask]-expect[mask])))
    assert err <= data['bound_violation'] + 1.e-10
    dump(d/'independent_fixed_voltage_review.json',dict(original_mps_sha256=sha(p),anchor_sha256=sha(anchor/'native_primal.npy'),point_review_sha256=sha(d/'independent_outcome_review.json'),coordinate_counts=dict(w=int(np.count_nonzero(w)),wr=int(np.count_nonzero(wr)),wi=int(np.count_nonzero(wi))),fixed_total=int(sum(mask)),max_voltage_fix_abs_error=err,objective_role=report['objective_role'],scope='positive reconstructed fixed-state witness in full BASE'))

if __name__=='__main__':voltage(sys.argv[1],Path(sys.argv[2]))
