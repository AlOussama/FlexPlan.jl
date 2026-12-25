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
    report=json.loads((d/'independent_base_point_review.json').read_bytes())
    p=B/'LPAC/native.mps'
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
    dump(d/'independent_fixed_voltage_review.json',dict(original_mps_sha256=sha(p),anchor_sha256=sha(anchor/'native_primal.npy'),point_review_sha256=sha(d/'independent_base_point_review.json'),coordinate_counts=dict(angles=len(angles),magnitudes=int(sum(m)),cosines=int(sum(c))),fixed_total=int(sum(mask)),max_voltage_fix_abs_error=err,objective_kind=report['objective_kind'],scope='positive reconstructed fixed-state witness in full BASE'))
def angle():
    model=B/'SOC-WR/native.mps'; other=B/'SOC-WR_angle_scaled'; rowdata={}; counts=collections.Counter(); sec=b''
    with model.open('rb') as a,(other/'native.mps').open('rb') as b:
        for u,v in itertools.zip_longest(a,b):
            assert u is not None and v is not None
            if not u.startswith(b' '): sec=u.split()[0]
            if u!=v:
                assert sec==b'COLUMNS'
                i,j,k=u.split(); ii,jj,kk=v.split()
                assert (i,j)==(ii,jj)
                val=float(k)
                assert math.ldexp(float(kk),26)==val
                rowdata.setdefault(j,[]).append((i,val))
                counts['changed_coefficients']+=1
            else: counts['identical_lines']+=1
    assert len(rowdata)==17472 and counts['changed_coefficients']==34944
    srcsense={}
    with model.open('rb') as a:
        for line in a:
            if not line.startswith(b' '): sec=line.split()[0]
            elif sec in [b'ROWS',b'RHS',b'COLUMNS']:
                bits=line.split(); j=bits[1]
                if j not in rowdata: continue
                if sec==b'ROWS': srcsense[j]=bits[0]
                if sec==b'RHS': assert float(bits[2])==0
                if sec==b'COLUMNS': assert (bits[0],float(bits[2])) in rowdata[j]
    for j,ls in rowdata.items(): assert sorted(abs(z) for i,z in ls)==[1,math.tan(math.pi/2)]
    manifest={r['row'].encode():(r['sense'].encode(),float(r['multiplier'])) for r in csv.DictReader((other/'scaled_angle_rows.csv').open())}
    assert set(manifest)==set(rowdata) and all(v==(srcsense[j],2**-26) for j,v in manifest.items())
    assert sha(other/'native_columns.csv')==sha(B/'SOC-WR/native_columns.csv')
    dump(other/'independent_angle_equivalence.json',dict(parent_mps=sha(model),scaled_mps=sha(other/'native.mps'),scaled_rows=len(rowdata),scale=2**-26,positive_binary_scaling_exponent=-26,counts=dict(counts),senses={k.decode():v for k,v in collections.Counter(srcsense.values()).items()},status='PASS_IDENTICAL_FEASIBLE_SET_IN_EXACT_ARITHMETIC'))
if sys.argv[1]=='angles': angle()
else: voltage(sys.argv[1],Path(sys.argv[2]))
