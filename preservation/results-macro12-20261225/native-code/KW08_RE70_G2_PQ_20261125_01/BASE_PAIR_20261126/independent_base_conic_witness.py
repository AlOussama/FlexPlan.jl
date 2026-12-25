"""Replay an independent Gurobi witness directly in the actual persisted MOSEK task, without optimizing."""
from pathlib import Path
import collections,json,math,sys
import numpy as np
from independent_base_cones import mosek,sha,ROOT,RUN
def read(path): return json.loads(path.read_bytes())
tpath=RUN/'native_cones.task.gz'
result=read(RUN/'outcome.json')
w=ROOT/'SOC-WR_feasibility'
x=np.load(w/'native_primal.npy')
assert sha(tpath)==read(RUN/'independent_base_soc_cone_review.json')['actual_binary_mosek_task_sha256']
assert sha(w/'native_primal.npy')==read(w/'independent_base_point_review.json')['evidence_sha256']['native_primal']
assert result['case_sha256']==read(w/'outcome.json')['case_sha256']
def violations(acts,kinds,lo,hi):
    return [max(0., a-h if k in (mosek.boundkey.fx,mosek.boundkey.up,mosek.boundkey.ra) else 0.,l-a if k in (mosek.boundkey.fx,mosek.boundkey.lo,mosek.boundkey.ra) else 0.) for a,k,l,h in zip(acts,kinds,lo,hi)]
with mosek.Task() as t:
    t.readdata(str(tpath)); n=t.getnumvar(); m=t.getnumcon()
    coord=[int(t.getvarname(i)[1:]) for i in range(n)]
    assert n==len(x) and len(set(coord))==n
    xx=x[coord]; maxvar=(0.,''); maxrow=(0.,''); counts=collections.Counter()
    for a in range(0,n,4096):
        b=min(n,a+4096); rv=violations(xx[a:b],*t.getvarboundslice(a,b)); idx=int(np.argmax(rv))
        if rv[idx]>maxvar[0]: maxvar=(float(rv[idx]),t.getvarname(a+idx))
    for a in range(0,m,4096):
        b=min(m,a+4096); ii,jj,coef=t.getarowslicetrip(a,b)
        parts=[[] for _ in range(b-a)]
        for i,j,k in zip(ii,jj,coef): parts[i-a].append(k*xx[j])
        rv=violations([math.fsum(y) for y in parts],*t.getconboundslice(a,b));idx=int(np.argmax(rv))
        if rv[idx]>maxrow[0]: maxrow=(float(rv[idx]),t.getconname(a+idx))
    maxcone=(0.,-1); lowest=(float('inf'),-1); lowest_head=(float('inf'),-1)
    for cone in range(t.getnumacc()):
        afes=t.getaccafeidxlist(cone); v=[]
        assert t.getdomaintype(t.getaccdomain(cone))==mosek.domaintype.quadratic_cone
        for z,b0 in zip(afes,t.getaccb(cone)):
            nz,idx,val=t.getafefrow(z)
            v.append(math.fsum([k*xx[j] for j,k in zip(idx,val)]+[t.getafeg(z),b0]))
        margin=v[0]-math.hypot(*v[1:]);counts[len(v)]+=1
        if margin<lowest[0]: lowest=margin,cone
        if v[0]<lowest_head[0]: lowest_head=v[0],cone
        if -margin>maxcone[0]: maxcone=-margin,cone
    assert counts=={3:17472,4:8736}
    out=dict(status='INDEPENDENT_APPROXIMATE_PRIMAL_REPLAY_IN_STORED_MOSEK_TASK',reviewer='/root/qa_week',input_mosek_task_sha256=sha(tpath),gurobi_null_objective_native_primal_sha256=sha(w/'native_primal.npy'),original_base_point_review_sha256=sha(w/'independent_base_point_review.json'),mosek_termination_result_sha256=sha(RUN/'outcome.json'),mosek_reported=dict(solution_status=result['termination'],problem_status=result['problem_status'],response=result['optimizer_response'],primal_count=result['result_count']),bounds_checked=n,linear_rows_checked=m,lorentz_cones_by_dimension=counts,largest_bound_violation=maxvar,largest_scalar_row_violation=maxrow,maximum_lorentz_violation=maxcone,smallest_lorentz_margin_and_zero_based_ACC_index=lowest,smallest_lorentz_head_and_zero_based_ACC_index=lowest_head,conclusion='Floating point primal audit and independently replayed solver status. Exact feasibility or infeasibility is not certified.',reviewer_code_sha256=sha(Path(__file__)))
    dest=RUN/'independent_contradictory_certificate_review.json'
    with dest.open('x') as f: json.dump(out,f,indent=2)
    print(sha(dest),maxvar,maxrow,maxcone,lowest,lowest_head)
