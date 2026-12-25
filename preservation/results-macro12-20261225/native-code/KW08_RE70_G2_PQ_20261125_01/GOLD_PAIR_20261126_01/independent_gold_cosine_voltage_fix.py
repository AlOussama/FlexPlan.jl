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
    coeffs={};cscols={}; low=np.zeros(len(x)); high=np.full(len(x),np.inf); angles=set(); sec=b''
    with p.open('rb') as f:
        for line in f:
            if not line.startswith(b' '):
                headers=line.split();sec=headers[0];row=headers[1] if sec==b'QCMATRIX' else None
            elif sec==b'COLUMNS':
                f=line.split()
                if f[1].startswith(b'qc') and float(f[2])==1:cscols[f[1]]=int(f[0][1:])
            elif sec==b'QCMATRIX':
                i,j,k=line.split()
                if i!=j:
                    assert float(k)<0
                    angles.update([int(i[1:]),int(j[1:])]);coeffs[row]=(int(i[1:]),int(j[1:]),-float(k))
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
    changes=0
    from fractions import Fraction
    max_exact=None
    for row,(i,j,k) in coeffs.items():
        l=cscols[row]; old=expect[l]
        expect[l]=min(old,1-k*(expect[i]-expect[j])**2-1e-12);changes+=int(old!=expect[l])
        gap=Fraction(x[l])+Fraction(k)*(Fraction(x[i])-Fraction(x[j]))**2-1
        max_exact=gap if max_exact is None else max(gap,max_exact)
    assert len(coeffs)==8736
    err=float(np.max(np.abs(x[mask]-expect[mask])))
    assert err<=data['bound_violation']+1.e-10
    dump(d/'independent_fixed_voltage_review.json',dict(original_mps_sha256=sha(p),anchor_sha256=sha(anchor/'native_primal.npy'),point_review_sha256=sha(d/'independent_outcome_review.json'),coordinate_counts=dict(angles=len(angles),magnitudes=int(sum(m)),cosines=int(sum(c))),fixed_total=int(sum(mask)),max_voltage_fix_abs_error=err,n_cosines_adjusted=changes,max_exact_original_cosine_residual=float(max_exact),exact_residual_numerator=str(max_exact.numerator),exact_residual_denominator=str(max_exact.denominator),objective_role=report['objective_role'],scope='positive reconstructed fixed-state witness in full BASE'))

if __name__=='__main__':voltage(sys.argv[1],Path(sys.argv[2]))
