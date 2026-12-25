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
def evaluate_inner_native(path, x, scale):
    names, senses, lookup = [], [], {}
    lower = np.zeros(len(x))
    upper = np.full(len(x), np.inf)
    section = None
    with path.open("rb") as stream:
        for line in stream:
            if line.startswith(b"*") or not line.strip():
                continue
            fields = line.split()
            if not line[:1].isspace():
                section = fields[0]
                if section == b"COLUMNS":
                    activity = np.zeros(len(names))
                    rhs = np.zeros(len(names))
                    quadratic = np.zeros(len(names), dtype=bool)
                elif section == b"QCMATRIX":
                    position = lookup[fields[1]]
                    quadratic[position] = True
                elif section not in (b"NAME", b"ROWS", b"RHS", b"BOUNDS", b"ENDATA", b"OBJSENSE"):
                    raise ValueError(("Unexpected MPS section", section))
                continue
            if section == b"ROWS":
                sense, name = fields
                assert name not in lookup
                lookup[name] = len(names)
                names.append(name)
                senses.append(sense)
            elif section == b"COLUMNS":
                v = x[int(fields[0][1:])]
                for name, token in zip(fields[1::2], fields[2::2]):
                    activity[lookup[name]] += float(token) * v
            elif section == b"RHS":
                for name, token in zip(fields[1::2], fields[2::2]):
                    rhs[lookup[name]] = float(token)
            elif section == b"QCMATRIX":
                v = x[int(fields[0][1:])]
                for col, token in zip(fields[1::2], fields[2::2]):
                    activity[position] += v * x[int(col[1:])] * float(token)
            elif section == b"BOUNDS":
                kind, _, column = fields[:3]
                i = int(column[1:])
                if kind == b"FR":
                    lower[i], upper[i] = -np.inf, np.inf
                elif kind == b"MI":
                    lower[i] = -np.inf
                elif kind == b"PL":
                    upper[i] = np.inf
                elif kind == b"FX":
                    lower[i] = upper[i] = float(fields[3])
                elif kind == b"LO":
                    lower[i] = float(fields[3])
                elif kind == b"UP":
                    upper[i] = float(fields[3])
                else:
                    raise ValueError(("Unexpected bound code", kind))
            elif section == b"OBJSENSE":
                assert fields[0] in (b"MIN", b"MINIMIZE")
    residual = activity - rhs
    s = np.asarray(senses)
    assert np.count_nonzero(s == b"N") == 1
    objective = float(residual[s == b"N"][0]) * scale
    violation = np.zeros(len(names))
    for sense in (b"E", b"L", b"G"):
        mask = s == sense
        values = residual[mask]
        violation[mask] = np.abs(values) if sense == b"E" else np.maximum(0, values if sense == b"L" else -values)
    max_bound = float(max(0., np.max(lower-x), np.max(x-upper)))
    witness = int(np.argmax(violation))
    return dict(annualized_EUR2025=objective, max_linear_constraint_violation=float(np.max(violation[~quadratic])),
                max_quadratic_constraint_violation=float(np.max(violation[quadratic],initial=0.0)), max_bound_violation=max_bound,
                worst_native_row=names[witness].decode(), max_any_constraint_violation=float(violation[witness]))



def point(name):
    form,mode,old,model=reference(name);dest=G/name;mr=read(dest/'independent_model.json');src=Path(mr['input_dir']);o=read(dest/'outcome.json')
    assert not o.get('restricted_witness_search') and o['objective_kind'] in ('feasibility_zero','restricted_primal_cost') and 'cost_cap_EUR2025' in o and o['dual_reductions']==0 and o['case_sha256']==mr['case_sha256'] and o['mps_sha256']==mr['solved_mps_sha256']
    log=dest/'native_solver.log';txt=log.read_text(errors='replace');assert 'Gurobi' in txt
    assert '0 linear objective coefficients' in txt
    ptxt=(src/'native_solver.log').read_text(errors='replace')
    dims=lambda t:tuple(map(int,re.search(r'Optimize a model with (\d+) rows, (\d+) columns and (\d+) nonzeros',t).groups()))
    a=dims(ptxt);b=dims(txt);assert b[0]==a[0]+1 and b[1]==a[1] and b[2]-a[2]==87918
    term=o['termination'];r=dict(cost_cap_EUR2025=o['cost_cap_EUR2025'],zero_objective_confirmed=True,exported_objective_kind=o['objective_kind'])|dict(source_scope='Original unscaled MPS and original AC case replay; optimization performed only on restricted inner model',termination=term,native_status=o['native_status'],result_count=o['result_count'],outcome_sha256=sha(dest/'outcome.json'),native_log_sha256=sha(log),model_review_sha256=sha(dest/'independent_model.json'),objective_role='budgeted null-objective search inside a restricted polyhedron',numerical_Gurobi_attributes={k:v for k,v in o.items() if any(s in k.lower() for s in ('dual','bound','optimal','gap','complem'))},native_optimality_class='Restricted model solver status; original-model optimality not implied',box_lower_bound=mr['verified_analytic_lower_bound'])
    markers={'OPTIMAL':'Optimal objective','SUBOPTIMAL':'Sub-optimal','NUMERIC':'Numerical trouble encountered','TIME_LIMIT':'Time limit','INFEASIBLE':'infeasible','MEMORY_LIMIT':'memory','INF_OR_UNBD':'infeasible or unbounded','UNBOUNDED':'unbounded','ITERATION_LIMIT':'Iteration limit'}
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
    scaled=evaluate_inner_native(src/'native.mps',native,divisor)
    assert abs(max(scaled['max_any_constraint_violation'],(scaled['annualized_EUR2025']-o['cost_cap_EUR2025'])/divisor)-o['native_constraint_violation'])<=1e-6*max(1.,o['native_constraint_violation'])
    assert abs(original['max_bound_violation']-o['bound_violation'])<=1e-8*max(1.,o['bound_violation'])
    vals=qa.affine_metrics(old,x);phy=qa.physical_metrics(old,read(F/'AC_CASE/case.json'),x,vals);cost=vals['cost',0,'0']
    assert math.isclose(cost,o['annualized_EUR2025'],rel_tol=5e-12) and math.isclose(cost,original['annualized_EUR2025'],rel_tol=2e-11)
    g={(h,int(i)):z for (k,h,i),z in vals.items() if k=='G2'}; assert len(g)==6216
    idx=min(g,key=g.get);fail=[(h,i) for (h,i),z in g.items() if z<-GOLD['G2_row_pu']['dimensioned_threshold']]
    pk=phy['largest_violations']['P_KCL_MW']['value'];qmargin=phy['quota_margin_MWh']
    r.update(cost_cap_margin_EUR=o['cost_cap_EUR2025']-cost,original_MPS=original,solver_MPS=scaled,original_cost_EUR2025=cost,physical_replay=phy,primal_sha256=o['primal_sha256'],native_primal_sha256=o['native_primal_sha256'],strength_policy=mode,min_G2_margin_pu=g[idx],min_G2_hour_and_certificate=idx,rows_failing_GOLD_G2=len(fail),hours_failing_G2=len(set(h for h,i in fail)),regions_failing_G2=len(set(i for h,i in fail)),GOLD_KCL_pass=pk<=GOLD['original_KCL_MW']['dimensioned_threshold'],GOLD_quota_pass=qmargin>=-GOLD['weekly_quota_MWh']['dimensioned_threshold'],GOLD_G2_pass=(not fail if mode=='G2' else None))
    write(dest/'independent_outcome_review.json',r)
def bind(name):
    d=G/name;src=G/name.removesuffix('_budget');form,mode,old,original=reference(name)
    e=read(src/'export.json');p=read(src/'profile.json')
    assert p['inner_lp'] and p['discrete_after_relaxation']==0 and p['G2_rows']==(6216 if mode=='G2' else 0)
    assert sha(src/'profile.json')==e['profile_sha256'] and sha(src/'native.mps')==e['native_mps_sha256']
    assert sha(src/'native_columns.csv')==e['native_columns_sha256']==sha(original/'native_columns.csv')==sha(old/'native_columns.csv')
    assert e['case_sha256']==sha(F/'AC_CASE/case.json')
    parents=[original,G/(name.split('_inner')[0]+'_model'),B/'SOC-WR_angle_scaled']
    h=next(h for h in parents if (h/'export.json').is_file() and read(h/'export.json')['native_mps_sha256']==p['parent_mps_sha256'])
    assert sha(h/'native.mps')==p['parent_mps_sha256']
    op=sha(original/'native.mps')
    assert op==read(original/'export.json')['native_mps_sha256']
    fp=G/(name.split('_inner')[0])/'independent_pairrow_cost_bound.json'
    r=dict(solved_mps_sha256=e['native_mps_sha256'],historical_mps_sha256=op,case_sha256=e['case_sha256'],input_dir=str(src),verified_analytic_lower_bound=(read(fp)['bound'] if fp.is_file() else None),original_coordinates_sha256=e['native_columns_sha256'],inner_parent_mps_sha256=p['parent_mps_sha256'],strength=mode)
    write(d/'independent_model.json',r)
if __name__=='__main__':
    name=sys.argv[1]
    if not (G/name/'independent_model.json').exists():bind(name)
    point(name)
