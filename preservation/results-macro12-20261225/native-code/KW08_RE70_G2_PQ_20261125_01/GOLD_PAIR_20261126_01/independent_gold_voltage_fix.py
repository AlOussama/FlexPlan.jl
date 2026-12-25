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
            elif sec==b'QCMATRIX':
                i,j,k=line.split()
                if i!=j:
                    assert float(k)<0
                    angles.update([int(i[1:]),int(j[1:])])
            elif sec==b'BOUNDS':
                t,_,v,*val=line.split(); j=int(v[1:]); z=float(val[0]) if val else 0
                if t in [b'FR',b'MI']: low[j]=-np.inf
                if t in [b'LO',b'FX']: low[j]=z
                if t in [b'UP',b'FX']: high[j]=z
                assert t in [b'FR',b'MI',b'LO',b'FX',b'UP',b'PL']
    m=(abs(low+.05)<1e-15)&(high==-low)
    c=(low==math.cos(math.pi/2))&(high==1)
    mask=m|c; mask[list(angles)]=True
    assert len(angles)==5712 and sum(m)==6216 and sum(c)==8736 and sum(mask)==20664
    expect=.9999*np.clip(y,low,high)+.0001*c
    err=float(np.max(np.abs(x[mask]-expect[mask])))
    assert err<1.e-12
    dump(d/'independent_fixed_voltage_review.json',dict(original_mps_sha256=sha(p),anchor_sha256=sha(anchor/'native_primal.npy'),point_review_sha256=sha(d/'independent_outcome_review.json'),coordinate_counts=dict(angles=len(angles),magnitudes=int(sum(m)),cosines=int(sum(c))),fixed_total=int(sum(mask)),max_voltage_fix_abs_error=err,objective_role=report['objective_role'],scope='positive reconstructed fixed-state witness in full BASE'))

if __name__=='__main__':voltage(sys.argv[1],Path(sys.argv[2]))
