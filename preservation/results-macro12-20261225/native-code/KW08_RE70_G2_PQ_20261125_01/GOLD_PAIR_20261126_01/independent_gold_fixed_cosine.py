"""Exact binary64 infeasibility certificate for tightly fixed LPAC voltage states."""
import collections,math,sys
from fractions import Fraction as Q
import numpy as np
from independent_gold import B,F,G,read,sha,write
def review(name):
    witness=G/(name+'_budget_witness');strict=G/(name+'_cap')
    a=read(witness/'outcome.json');b=read(strict/'outcome.json');fix=read(witness/'independent_fixed_voltage_review.json')
    assert b['restricted_witness_search']==a['restricted_witness_search'] and b['termination']=='INFEASIBLE' and fix['max_voltage_fix_abs_error']==0.
    x=np.load(witness/'native_primal.npy')
    anchor=(F/'LPAC_scaled') if name=='LPAC_G2' else (B/'LPAC_noaggregate')
    y=np.load(anchor/'native_primal.npy')
    assert sha(anchor/'native_primal.npy')==fix['anchor_sha256']
    model=read(witness/'independent_model.json')
    p=__import__('pathlib').Path(model['input_dir'])/'native.mps';assert sha(p)==b['mps_sha256']
    lo=np.zeros(len(x));hi=np.full(len(x),np.inf)
    loc={};rhs={};linear=collections.defaultdict(list);quad=collections.defaultdict(list)
    with p.open('rb') as f:
        for line in f:
            if not line.startswith(b' '):
                v=line.split();sec=v[0];row=v[1] if sec==b'QCMATRIX' else None; continue
            v=line.split()
            if sec==b'ROWS' and v[1].startswith(b'qc'):loc[v[1]]=v[0]
            if sec==b'RHS' and v[1].startswith(b'qc'):rhs[v[1]]=float(v[2])
            if sec==b'COLUMNS' and v[1].startswith(b'qc'):linear[v[1]].append((int(v[0][1:]),float(v[2])))
            if sec==b'QCMATRIX':quad[row].append((int(v[0][1:]),int(v[1][1:]),float(v[2])))
            if sec==b'BOUNDS':
                t=v[0];j=int(v[2][1:]);z=float(v[3]) if len(v)>3 else None
                if t in (b'FX',b'LO'):lo[j]=z
                if t in (b'FX',b'UP'):hi[j]=z
                if t in (b'FR',b'MI'):lo[j]=-np.inf
                if t in (b'FR',b'PL'):hi[j]=np.inf
    y=np.clip(y,lo,hi)
    margins=[]
    for row,terms in quad.items():
        if not any(i!=j for i,j,_ in terms):continue
        diag=[(j,k) for j,i,k in terms if i==j];i,k=diag[0];j,kk=diag[1];assert k==kk>0 and sorted(t for l,h,t in terms if l!=h)==[-k,-k]
        (c,coef),=linear[row];assert coef==rhs[row]==1 and loc[row]==b'L'
        assert lo[c]==math.cos(math.pi/2) and hi[c]==1.
        target=(.9999*y[i],.9999*y[j],.9999*y[c]+.0001);assert target==(x[i],x[j],x[c])
        value=Q(float(x[c]))+Q(k)*(Q(float(x[i]))-Q(float(x[j])))**2-1
        margins.append((value,row,[i,j,c]))
    assert len(margins)==8736
    peak,row,coords=max(margins);cut=Q(b['feasibility_tolerance']);wide=Q(a['feasibility_tolerance'])
    assert peak>cut and peak<wide
    record=dict(source='Original coefficient and all three fixed-state variables read as exact binary rationals',scope='Only this fixed voltage profile. The original free-voltage LPAC problem and its optimum are not ruled out.',original_mps_sha256=sha(p),positive_point_sha256=sha(witness/'native_primal.npy'),strict_fixed_outcome_sha256=sha(strict/'outcome.json'),independent_fix_replay_sha256=sha(witness/'independent_fixed_voltage_review.json'),all_cosine_rows=len(margins),strict_native_tolerance=float(cut),looser_native_tolerance=float(wide),number_strict_positive=sum(v>0 for v,_,_ in margins),above_strict_tol=sum(v>cut for v,_,_ in margins),above_looser_tol=sum(v>wide for v,_,_ in margins),worst_original_QC=row.decode(),angle_i_angle_j_cosine_native_ids=coords,exact_worst_violation=dict(numerator=str(peak.numerator),denominator=str(peak.denominator),value=float(peak)),programme_sha256=sha(__import__('pathlib').Path(__file__)),status='EXACT_INFEASIBILITY_OF_FIXED_PROFILE_PROVEN')
    write(strict/'independent_fixed_cosine_certificate.json',record)
    print(name,record['above_strict_tol'],record['worst_original_QC'],float(peak))
for s in ['LPAC_BASE','LPAC_G2']:review(s)

