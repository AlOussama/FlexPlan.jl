"""Audit a constructed weekly candidate against the original matrix, physical case and parent vectors."""
import math,sys
from pathlib import Path
import numpy as np
from independent_gold import B,F,G,GOLD,qa,reference,sha,read,rows,write
def review(name):
    p=G/name;o=read(p/'outcome.json')
    form,mode,src,m=reference(name);e=read(m/'export.json');ip=m/'native.mps'
    assert e['native_mps_sha256']==sha(ip)==o['mps_sha256'] and e['case_sha256']==o['case_sha256']==sha(F/'AC_CASE/case.json')
    assert o['objective_kind']=='convex_combination' and o['native_status'] is None and o['termination']=='CONSTRUCTED'
    par=[G/'SOC_BASE_inner_crossover',B/'SOC-WR_feasibility']
    w=o['second_weight'];assert 0<=w<=1
    assert o['parent_points']==[sha(f/'native_primal.npy') for f in par]
    a,b=[np.load(f/'native_primal.npy') for f in par]
    x=np.load(p/'native_primal.npy');assert np.array_equal(x,a+w*(b-a))
    assert sha(p/'native_primal.npy')==o['native_primal_sha256'] and sha(p/'primal.csv')==o['primal_sha256']
    mapping={int(r['index']):int(r['native']) for r in rows(m/'native_columns.csv')}
    jx={0:1.}
    for r in rows(p/'primal.csv'):
        j=int(r['index']);z=float(r['value']);assert j not in jx and z==x[mapping[j]];jx[j]=z
    assert set(jx)-{0}==set(mapping)
    original=qa.evaluate_native(ip,x,e['objective_divisor']);val=qa.affine_metrics(src,jx);phys=qa.physical_metrics(src,read(F/'AC_CASE/case.json'),jx,val)
    cost=val['cost',0,'0'];g={(h,i):v for (k,h,i),v in val.items() if k=='G2'}
    assert len(g)==6216 and math.isclose(cost,o['annualized_EUR2025'],rel_tol=5e-12)
    assert math.isclose(cost,original['annualized_EUR2025'],rel_tol=2e-11)
    worst=min(g,key=g.get);fail=[z for z,v in g.items() if v<-GOLD['G2_row_pu']['dimensioned_threshold']]
    c=dict(status='INDEPENDENT_ORIGINAL_MIXED_POINT_CHECKED',termination='CONSTRUCTED',result_count=1,primal_sha256=sha(p/'primal.csv'),native_primal_sha256=sha(p/'native_primal.npy'),outcome_sha256=sha(p/'outcome.json'),original_model_sha256=sha(ip),physical_case_sha256=e['case_sha256'],exact_binary64_vector_mix_reproduced=True,parent_points=o['parent_points'],weight=w,original_cost_EUR2025=cost,original_MPS=original,physical_replay=phys,min_G2_margin_pu=g[worst],rows_failing_GOLD_G2=len(fail),hours_failing_GOLD_G2=len(set(z[0] for z in fail)),GOLD_KCL_pass=phys['largest_violations']['P_KCL_MW']['value']<=GOLD['original_KCL_MW']['dimensioned_threshold'],GOLD_quota_pass=phys['quota_margin_MWh']>=-GOLD['weekly_quota_MWh']['dimensioned_threshold'],GOLD_G2_pass=None,programme_sha256=sha(Path(__file__)))
    write(p/'independent_outcome_review.json',c)
    print(cost,phys['quota_margin_MWh'],original,phys['largest_violations']['P_KCL_MW'],phys['largest_violations']['Q_KCL_MVAr'])
review(sys.argv[1])

