"""Exact domain-only lower bound on each cost objective and independent weekly primal replay (no solver)."""
import collections,csv,hashlib,itertools,json,math,re,sys
from fractions import Fraction
from pathlib import Path
import numpy as np
G=Path(__file__).resolve().parent
A=G.parent
B=A/'BASE_PAIR_20261126'; sys.path.insert(0,str(B))
import independent_base_point as qa
from independent_base_point import sha,read,rows
F=G.parent/'CONFIRMED_QBOX'
GOLD=read(qa.GOLD)['maxima']
def write(p,r):
    r['reviewer']='/root/qa_week'
    r['reviewer_code_sha256']=sha(Path(__file__))
    with p.open('x') as f:json.dump(r,f,indent=2,allow_nan=False)
    print(p,sha(p))
def reference(name):
    form='SOC-WR' if name.startswith('SOC') else 'LPAC'
    mode=name.split('_')[1]
    assert mode in ('BASE','G2')
    old=F/(form+'_native')
    model=B/form if mode=='BASE' else old
    return form,mode,old,model
def independent_scaling(parent,scaled):
    modified=collections.defaultdict(list);sec=b''; unchanged=0
    with parent.open('rb') as a,scaled.open('rb') as b:
        for u,v in itertools.zip_longest(a,b):
            assert u and v
            if not u.startswith(b' '):sec=u.split()[0]
            if u==v:unchanged+=1;continue
            assert sec==b'COLUMNS'
            i,j,x=u.split();ii,jj,y=v.split();assert(i,j)==(ii,jj) and math.ldexp(float(y),26)==float(x)
            modified[j].append((i,float(x)))
    assert len(modified)==17472
    assert all(sorted(abs(k) for _,k in vals)==[1,math.tan(math.pi/2)] for vals in modified.values())
    senses=collections.Counter();nz=0
    with parent.open('rb') as a:
        for line in a:
            if not line.startswith(b' '): sec=line.split()[0];continue
            if sec not in (b'ROWS',b'RHS',b'COLUMNS'):continue
            vals=line.split(); j=vals[1]
            if j not in modified:continue
            if sec==b'RHS':assert float(vals[2])==0.
            elif sec==b'ROWS':senses[vals[0].decode()]+=1
            else:assert (vals[0],float(vals[2])) in modified[j];nz+=1
    assert nz==34944 and sum(senses.values())==17472
    return dict(multiplier=2**-26,signed_rows=17472,senses=dict(senses),changed_entries=nz,identical_lines=unchanged)
def box_bound(path,divisor):
    assert divisor==1048576.
    coeff={}; lower={};upper={}; rowobj=None; constant=0.;sec=b''
    with path.open('rb') as f:
        for line in f:
            if not line.startswith(b' '):
                sec=line.split()[0]
                if sec==b'QCMATRIX':break
            elif sec==b'ROWS':
                sense,n=line.split()
                if sense==b'N': assert rowobj is None;rowobj=n
            elif sec==b'COLUMNS':
                col,n,z=line.split()
                if n==rowobj and float(z)!=0:
                    assert col not in coeff
                    coeff[col]=float(z)
            elif sec==b'RHS':
                _,n,z=line.split()
                if n==rowobj:constant=-float(z)
            elif sec==b'BOUNDS':
                kind,_,col,*val=line.split()
                if col not in coeff:continue
                z=float(val[0]) if val else None
                if kind in (b'FR',b'MI'):lower[col]=-math.inf
                if kind in (b'FR',b'PL'):upper[col]=math.inf
                if kind in (b'FX',b'LO'):lower[col]=z
                if kind in (b'FX',b'UP'):upper[col]=z
    invalid=[];ans=Fraction(constant)
    for i,k in coeff.items():
        limit=lower.get(i,0.) if k>0 else upper.get(i,math.inf)
        if not math.isfinite(limit):invalid.append(i.decode())
        else:ans+=Fraction(k)*Fraction(limit)
    return dict(type='analytic separable box relaxation of original cost minimization',finite=not invalid,n_unbounded_favorable_coordinates=len(invalid),unbounded_examples=invalid[:3],objective_nnz=len(coeff),constant_EUR2025=constant*divisor,value_lower_EUR2025=float(ans*int(divisor)) if not invalid else None,exact_numerator=str((ans*int(divisor)).numerator) if not invalid else None,exact_denominator=str((ans*int(divisor)).denominator) if not invalid else None)
def model_review(name,selected):
    form,mode,old,model=reference(name)
    orig=model/'native.mps';inp=selected/'native.mps'
    e=read(model/'export.json');new=read(selected/'export.json');prof=read(selected/'profile.json')
    o=sha(orig);h=sha(inp)
    assert e['native_mps_sha256']==o and new['native_mps_sha256']==h
    assert sha(selected/'profile.json')==new['profile_sha256']
    assert sha(selected/'native_columns.csv')==sha(model/'native_columns.csv')==sha(old/'native_columns.csv')==new['native_columns_sha256']
    assert new['case_sha256']==e['case_sha256']==sha(F/'AC_CASE/case.json')
    assert prof['G2_rows']==(6216 if mode=='G2' else 0) and prof['added_project_Q_rows']==24864 and prof['discrete_after_relaxation']==0
    transform=None if h==o else independent_scaling(orig,inp)
    r=dict(formulation=form,strength=mode,input_dir=str(selected),historical_mps_sha256=o,solved_mps_sha256=h,case_sha256=new['case_sha256'],native_coordinates_sha256=new['native_columns_sha256'],G2_rows=prof['G2_rows'],source_variables=e['variables'],source_physical_terms_sha256=sha(old/'audit_terms.csv'),source_terminals_sha256=sha(old/'terminal_coordinates.csv'),positive_row_scaling=transform,verified_analytic_lower_bound=box_bound(orig,e['objective_divisor']))
    write(G/name/'independent_model.json',r)
def point(name):
    form,mode,old,model=reference(name);dest=G/name;mr=read(dest/'independent_model.json');src=Path(mr['input_dir']);o=read(dest/'outcome.json')
    assert o['objective_kind']=='feasibility_zero' and o['dual_reductions']==0 and 'cost_cap_EUR2025' in o and o['case_sha256']==mr['case_sha256'] and o['mps_sha256']==mr['solved_mps_sha256']
    log=dest/'native_solver.log';txt=log.read_text(errors='replace');assert 'Gurobi' in txt
    term=o['termination']
    assert '0 linear objective coefficients' in txt and 'DualReductions' in txt
    if o.get('restricted_witness_search'):
        assert form=='LPAC' and o['restricted_witness_search']['fixed_voltage_variables']==20664
        candidates=[B/'LPAC_noaggregate/native_primal.npy',F/'LPAC_scaled/native_primal.npy']
        assert any(sha(p)==o['restricted_witness_search']['reference_sha256'] for p in candidates)
    ref_log=next(p for p in [model/'native_solver.log',old/'native_solver.log'] if p.is_file())
    dims=lambda log:tuple(map(int,re.search(r'Optimize a model with (\d+) rows, (\d+) columns and (\d+) nonzeros',log).groups()))
    original_counts=dims(ref_log.read_text(errors='replace')); actual_counts=dims(txt)
    assert actual_counts[0]==original_counts[0]+1 and actual_counts[1]==original_counts[1]
    assert actual_counts[2]-original_counts[2]==mr['verified_analytic_lower_bound']['objective_nnz']
    r=dict(parent_log_model_dimensions=original_counts,current_log_model_dimensions=actual_counts,budget_row_nonzeros=actual_counts[2]-original_counts[2])|dict(termination=term,native_status=o['native_status'],result_count=o['result_count'],outcome_sha256=sha(dest/'outcome.json'),native_log_sha256=sha(log),model_review_sha256=sha(dest/'independent_model.json'),objective_role='zero objective with cost cap',restricted_search=o.get('restricted_witness_search'),cost_cap_EUR2025=o['cost_cap_EUR2025'],numerical_Gurobi_attributes={k:v for k,v in o.items() if any(s in k.lower() for s in ('dual','bound','optimal','gap','complem'))},native_optimality_class='feasibility search only; no cost lower bound inferred',box_lower_bound=mr['verified_analytic_lower_bound'])
    markers={'OPTIMAL':'Optimal objective','SUBOPTIMAL':'Sub-optimal','NUMERIC':'Numerical trouble encountered','TIME_LIMIT':'Time limit','INFEASIBLE':'infeasible','MEMORY_LIMIT':'memory'}
    assert markers[term].lower() in txt.lower()
    lines=re.findall(r'^\s*\d+\s+[-+\d.Ee]+\s+[-+\d.Ee]+\s+[-+\d.Ee]+\s+[-+\d.Ee]+\s+[-+\d.Ee]+\s+\d+s\s*$',txt,re.M)
    r['terminal_barrier_log_line']=lines[-1].strip() if lines else None
    if o['result_count']==0:
        assert not (dest/'native_primal.npy').exists()
        write(dest/'independent_outcome_review.json',r);return
    assert sha(dest/'native_primal.npy')==o['native_primal_sha256'] and sha(dest/'primal.csv')==o['primal_sha256']
    native=np.load(dest/'native_primal.npy');mapping={int(q['index']):int(q['native']) for q in rows(src/'native_columns.csv')};x={0:1.}
    for row in rows(dest/'primal.csv'):
        j=int(row['index']);z=float(row['value']);assert j not in x and native[mapping[j]]==z and math.isfinite(z);x[j]=z
    assert set(x)-{0}==set(mapping) and np.isfinite(native).all()
    divisor=read(src/'export.json')['objective_divisor'];original=qa.evaluate_native(model/'native.mps',native,divisor)
    scaled=qa.evaluate_native(src/'native.mps',native,divisor) if mr['positive_row_scaling'] else original
    assert abs(max(scaled['max_any_constraint_violation'],(scaled['annualized_EUR2025']-o['cost_cap_EUR2025'])/divisor)-o['native_constraint_violation'])<=1e-6*max(1.,o['native_constraint_violation'])
    assert abs(original['max_bound_violation']-o['bound_violation'])<=1e-8*max(1.,o['bound_violation'])
    vals=qa.affine_metrics(old,x);phy=qa.physical_metrics(old,read(F/'AC_CASE/case.json'),x,vals);cost=vals['cost',0,'0']
    assert math.isclose(cost,o['annualized_EUR2025'],rel_tol=5e-12) and math.isclose(cost,original['annualized_EUR2025'],rel_tol=2e-11)
    g={(h,int(i)):z for (k,h,i),z in vals.items() if k=='G2'}; assert len(g)==6216
    idx=min(g,key=g.get);fail=[(h,i) for (h,i),z in g.items() if z<-GOLD['G2_row_pu']['dimensioned_threshold']]
    pk=phy['largest_violations']['P_KCL_MW']['value'];qmargin=phy['quota_margin_MWh']
    r.update(cost_cap_margin_EUR=o['cost_cap_EUR2025']-cost,original_MPS=original,solver_MPS=scaled,original_cost_EUR2025=cost,physical_replay=phy,primal_sha256=o['primal_sha256'],native_primal_sha256=o['native_primal_sha256'],strength_policy=mode,min_G2_margin_pu=g[idx],min_G2_hour_and_certificate=idx,rows_failing_GOLD_G2=len(fail),hours_failing_G2=len(set(h for h,i in fail)),regions_failing_G2=len(set(i for h,i in fail)),GOLD_KCL_pass=pk<=GOLD['original_KCL_MW']['dimensioned_threshold'],GOLD_quota_pass=qmargin>=-GOLD['weekly_quota_MWh']['dimensioned_threshold'],GOLD_G2_pass=(not fail if mode=='G2' else None))
    write(dest/'independent_outcome_review.json',r)
if __name__=='__main__':
 if sys.argv[1]=='model':model_review(sys.argv[2],Path(sys.argv[3]))
 else:point(sys.argv[2])
