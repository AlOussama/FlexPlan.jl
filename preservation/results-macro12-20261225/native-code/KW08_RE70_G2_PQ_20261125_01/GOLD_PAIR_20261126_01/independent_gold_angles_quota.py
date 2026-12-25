"""Exact raw SOC angle and strict quota diagnostics on two already archived points; no new point written."""
from collections import defaultdict
from fractions import Fraction as Q
from pathlib import Path
import csv,math,sys
import numpy as np
from independent_gold import G,B,F,rows,sha,read,write
cost=G/'SOC_BASE_inner_crossover';safe=B/'SOC-WR_feasibility'
x=np.load(cost/'native_primal.npy');y=np.load(safe/'native_primal.npy')
model=B/'SOC-WR/native.mps'
angle={r['row'].encode():r['sense'] for r in rows(B/'SOC-WR_angle_scaled/scaled_angle_rows.csv')}
data=defaultdict(list);sense={}
with model.open('rb') as f:
    for l in f:
        if not l.startswith(b' '):
            sec=l.split()[0]
            if sec==b'BOUNDS':break
        elif sec in (b'COLUMNS',b'ROWS',b'RHS'):
            b=l.split()
            if b[1] not in angle:continue
            if sec==b'COLUMNS':data[b[1]].append((int(b[0][1:]),float(b[2])))
            if sec==b'ROWS':sense[b[1]]=b[0].decode();assert sense[b[1]]==angle[b[1]]
            if sec==b'RHS':assert float(b[2])==0.
pairs=defaultdict(set);T=math.tan(math.pi/2);Tq=Q(T);bad=[];weights=[];smallest=None
for row,co in data.items():
    sign=1 if sense[row]=='G' else -1;co=sorted([(i,sign*v) for i,v in co],key=lambda v:abs(v[1]))
    (i,a),(r,t)=co
    assert abs(a)==1 and t==T
    pairs[r,i].add(int(a));sx=Tq*Q(x[r])+int(a)*Q(x[i]);sy=Tq*Q(y[r])+int(a)*Q(y[i])
    if smallest is None or sy<smallest:smallest=sy
    if sx<0:
        bad.append((abs(sx),row.decode(),r,i));assert sy>=0
        weights.append((-sx/(sy-sx),row.decode()))
assert len(pairs)==8736 and len(data)==17472 and all(v=={-1,1} for v in pairs.values())
changes=[];post_min=None
for r,i in pairs:
    shifted=max(x[r],math.nextafter(abs(x[i])/T,math.inf))
    gap=Tq*Q(shifted)-abs(Q(x[i]))
    if post_min is None or gap<post_min:post_min=gap
    if shifted>x[r]:changes.append((shifted-x[r],r,i,x[r],x[i],shifted))
lookup={int(v['index']):int(v['native']) for v in rows(B/'SOC-WR/native_columns.csv')}
terms=[]
for r in rows(F/'SOC-WR_native/audit_terms.csv'):
    if r['metric']=='wind_pv':terms.append((int(r['index']),Q(float(r['coefficient']))))
load=sum((Q(v['pd'])*100 for h in read(F/'AC_CASE/case.json')['nw'].values() for v in h['load'].values()),Q())
def quota(vec):
    return sum((c*(Q(vec[lookup[j]]) if j else 1) for j,c in terms),Q()) - Q(7,10)*load
mx=quota(x);my=quota(y);lq=-mx/(my-mx) if mx<0 else Q();la,row=max(weights,default=(Q(),''))
worst,n,wr,wi=max(bad);hi,ir,ii,vru,viu,tar=max(changes)
r=dict(status='EXACT_SOURCE_ROW_AND_STRICT_QUOTA_DIAGNOSIS',source_mps_sha256=sha(model),cost_point_primal_sha256=sha(cost/'native_primal.npy'),strict_witness_primal_sha256=sha(safe/'native_primal.npy'),physical_case_sha256=sha(F/'AC_CASE/case.json'),cost_point_exact_QUOTA_margin_MWh=float(mx),strict_witness_exact_QUOTA_margin_MWh=float(my),min_witness_mix_weight_for_strict_QUOTA=float(lq),min_witness_mix_weight_for_all_angles=float(la),angle_limiting_row=row,verified_angular_rows=17472,exact_angular_violations=len(bad),worst_angular_row=n,worst_angular_raw_violation=float(worst),worst_angular_normalized_to_wr=float(worst/Tq),reference_minimum_exact_angular_margin=float(smallest),coordinates_changed_by_proposed_direct_wr_projection=len(changes),maximum_direct_wr_adjustment=hi,worst_projection_native_wr_wi_columns=[ir,ii],worst_projection_original_wr_wi=[vru,viu],worst_projected_wr_value=tar,post_projection_minimum_exact_unscaled_angle_margin=float(post_min),proposed_minimum_weight_for_both_before_final_vector_rounding=float(max(la,lq)),caveat='Row and quota diagnostics only. No new candidate written. Full feasibility and costs require original replay of archived rounded candidate.',programme_sha256=sha(Path(__file__)))
write(cost/'independent_angle_quota_diagnosis.json',r)
print(r)
