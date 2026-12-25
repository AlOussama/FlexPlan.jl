"""Independently test a MOSEK primal-infeasibility ray against the archived ACC task (no optimize call)."""
from collections import defaultdict
from fractions import Fraction
from pathlib import Path
import json,math,sys
import numpy as np
from independent_base_cones import mosek,sha,ROOT,RUN
D=ROOT/'SOC-WR_conic_certificate_replay'
def read(f): return json.loads(f.read_bytes())
class Dyadic:
    def __init__(self):self.terms=defaultdict(int)
    def add(self,a,b=1.):
        if a and b:
            n,d=float(a).as_integer_ratio();nn,dd=float(b).as_integer_ratio()
            self.terms[d.bit_length()+dd.bit_length()-2]+=n*nn
    def exact(self):
        k=max(self.terms,default=0)
        return Fraction(sum(v<<(k-j) for j,v in self.terms.items()),1<<k)
def exact_report(x):return dict(float=float(x),numerator=str(x.numerator),denominator=str(x.denominator))
out=read(D/'outcome.json'); archive=D/'reported_certificate.npz'; post=D/'postsolve.task.gz'; model=RUN/'native_cones.task.gz'
assert out['termination']=='solsta.prim_infeas_cer' and out['ray_sha256']==sha(archive) and out['postsolve_sha256']==sha(post) and out['source_sha256']==sha(model)
keys=('y','slc','suc','slx','sux','accdotys')
with np.load(archive) as z: ray={k:z[k] for k in keys}
assert all(np.isfinite(b).all() for b in ray.values())
with mosek.Task() as p:
    raw = D/'independent_uncompressed_postsolve.task'; assert raw.samefile(post)
    p.readdata(str(raw)); s=mosek.soltype.itr
    poststatus=str(p.getsolsta(s))
    postdef=bool(p.solutiondef(s))
    postmatch=False
    if p.getsolsta(s)==mosek.solsta.prim_infeas_cer:
        postmatch=all(np.array_equal(np.asarray(getattr(p,'get'+k)(s)),ray[k]) for k in keys)
        assert postmatch
with mosek.Task() as t:
    t.readdata(str(model)); n=t.getnumvar(); m=t.getnumcon()
    assert t.getobjsense()==mosek.objsense.minimize
    assert len(ray['y'])==len(ray['slc'])==len(ray['suc'])==m and len(ray['slx'])==len(ray['sux'])==n
    supports={}; beta=Dyadic(); ray_norm=max(float(np.max(np.abs(x))) for x in ray.values())
    for label,N,method,kl,ku in [('rows',m,t.getconboundslice,'slc','suc'),('variables',n,t.getvarboundslice,'slx','sux')]:
        support=0.;neg=0.; negcount=0; absent_count=0
        for a in range(0,N,4096):
            b=min(a+4096,N); kinds,lo,hi=method(a,b)
            for i,k in enumerate(kinds):
                il=a+i;vl=ray[kl][il];vu=ray[ku][il]
                neg=max(neg,-vl,-vu);negcount+=int(vl<0)+int(vu<0)
                if k in (mosek.boundkey.fx,mosek.boundkey.ra,mosek.boundkey.lo):beta.add(lo[i],vl)
                else:support=max(support,abs(vl));absent_count+=int(vl!=0)
                if k in (mosek.boundkey.fx,mosek.boundkey.ra,mosek.boundkey.up):beta.add(-hi[i],vu)
                else:support=max(support,abs(vu));absent_count+=int(vu!=0)
        supports[label]=dict(max_negative=float(neg),negative_count=negcount,max_unavailable_bound_multiplier=float(support),unavailable_nonzero=absent_count)
    f_terms=defaultdict(list); flat=ray['accdotys']; start=0; worst_margin=(float('inf'),-1,None); violated_cones=0
    for i in range(t.getnumacc()):
        afes=t.getaccafeidxlist(i); dot=flat[start:start+len(afes)];start+=len(afes)
        assert t.getdomaintype(t.getaccdomain(i))==mosek.domaintype.quadratic_cone
        margin=dot[0]-math.hypot(*dot[1:])
        if margin<worst_margin[0]:worst_margin=(float(margin),i,[float(y) for y in dot])
        violated_cones+=int(margin<0.)
        for z,b0,val in zip(afes,t.getaccb(i),dot):
            nz,js,cs=t.getafefrow(z)
            for j,c in zip(js,cs): f_terms[j].append((c,val))
            assert b0==0. and t.getafeg(z)==0.
    assert start==len(flat)
    def exact_station(pairs):
        s=Dyadic()
        for a,b in pairs:s.add(a,b)
        return s.exact()
    p=worst_margin[2]; cs=Dyadic();cs.add(p[0],p[0])
    for z in p[1:]:cs.add(-z,z)
    cone=dict(count=t.getnumacc(),violated_by_norm_in_binary64=violated_cones,lowest_margin=worst_margin[0],worst_ACC=worst_margin[1],worst_point=p,exact_squared_margin=exact_report(cs.exact()))
    row_residual=ray['slc']-ray['suc']-ray['y']; i=int(np.argmax(np.abs(row_residual))); rex=exact_station([(1,ray['slc'][i]),(-1,ray['suc'][i]),(-1,ray['y'][i])])
    rows=dict(absolute_max_binary64=float(abs(row_residual[i])),row=t.getconname(i),exact_reference_at_this_row=exact_report(rex))
    sep=beta.exact(); best={}; all_nonzero=0; free_nonzero=0
    primal=np.load(ROOT/'SOC-WR_feasibility/native_primal.npy')
    residual_primal_dot=[]
    for a in range(0,n,4096):
        b=min(a+4096,n)
        ii,jj,cs=t.getacolslicetrip(a,b);parts=[[] for _ in range(b-a)]
        for i,j,c in zip(ii,jj,cs):parts[j-a].append((c,ray['y'][i]))
        kinds,_,_=t.getvarboundslice(a,b)
        for k,pairs in enumerate(parts):
            j=a+k
            pairs.extend(f_terms.get(j,()));pairs.extend(((1.,ray['slx'][j]),(-1.,ray['sux'][j])))
            val=math.fsum(float(i)*float(z) for i,z in pairs);fr=kinds[k]==mosek.boundkey.fr
            all_nonzero+=int(val!=0);free_nonzero+=int(fr and val!=0.)
            name=t.getvarname(j);residual_primal_dot.append(val*primal[int(name[1:])])
            for label in (('all','free') if fr else ('all',)):
                if label not in best or abs(val)>best[label]['absolute_max_binary64']:
                    ex=exact_station(pairs)
                    best[label]=dict(absolute_max_binary64=abs(val),variable=name,exact_reference_at_this_coordinate=exact_report(ex),relative_to_ray_infinity_norm=abs(val)/ray_norm,relative_to_separation=abs(val/float(sep)) if sep else None,sum_of_absolute_products=math.fsum(abs(float(i)*float(z)) for i,z in pairs))
    failed=any(x['exact_reference_at_this_coordinate']['numerator']!='0' for x in best.values()) or rows['exact_reference_at_this_row']['numerator']!='0' or sep<=0 or cs.exact()<0 or any(s['max_negative'] or s['max_unavailable_bound_multiplier'] for s in supports.values())
    rep=dict(status='REPORTED_RAY_FAILS_EXACT_CERTIFICATE_CONDITIONS' if failed else 'NO_FAILURE_AT_RECHECKED_EXACT_COORDINATES',reviewer='/root/qa_week',postsolve_inner_status=poststatus,postsolve_solution_defined=postdef,postsolve_ray_duplicate_verified=postmatch,source_model_sha256=sha(model),postsolve_sha256=sha(post),native_serialized_ray_sha256=sha(archive),outcome_sha256=sha(D/'outcome.json'),original_feasible_witness_sha256=sha(ROOT/'SOC-WR_feasibility/native_primal.npy'),mosek_formulation_reference='https://docs.mosek.com/11.0/pythonapi/prob-def-conic.html',methods='Independent direct task export, exact dyadic arithmetic at reported worst coordinates and for separation. The exported NPZ carries the archived ray; availability of a duplicate in the postsolve task is separately reported.',ray_max_norm=ray_norm,multiplier_signs_and_absent_bound_support=supports,row_dual_consistency=rows,dual_cone_membership=cone,stationarity=best,free_stationarity_nonzero_binary64_count=free_nonzero,all_stationarity_nonzero_binary64_count=all_nonzero,separation=exact_report(sep),stationarity_dotted_with_numerical_primal=math.fsum(residual_primal_dot),reviewer_code_sha256=sha(Path(__file__)))
    dest=D/'independent_farkas_ray_review.json'
    with dest.open('x') as f:json.dump(rep,f,indent=2,allow_nan=False)
    print(sha(dest),rep['status'],best['free'],float(sep),cone['lowest_margin'],supports)

