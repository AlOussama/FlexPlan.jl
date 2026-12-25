import ctypes as ct
import csv, hashlib, json, os, time
from pathlib import Path
import numpy as np
from scipy.sparse import csr_matrix
out = Path(__file__).resolve().parent
results = out.parent.parent
src = results/'TECH_FULL37_KW08_RE70_SEQUENTIAL_CONDITIONED_20261120_01/03_G2_MILP'
original = results/'TECH_FULL37_KW08_RE70_STRENGTH_COMPARISON_20261118_01'
def digest(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for block in iter(lambda:f.read(1048576), b''): h.update(block)
    return h.hexdigest()
def load(p): return json.loads(p.read_bytes())
def publish(name,value):
    p=out/name
    assert not p.exists()
    with p.with_suffix('.partial').open('x',encoding='utf-8') as f: json.dump(value,f,indent=2,allow_nan=False)
    p.with_suffix('.partial').rename(p)
receipt=load(src/'actual_native_preflight.json')
signature=digest(src/'actual_native_model.json')
assert signature==receipt['native_model_sha256']=='c5b2ac5bc83639fda2a8201cef78def73a94a6278f960847f3c80171869f9589'
case_sha=digest(original/'CASES/G2/case.json')
assert case_sha==receipt['case_sha256'] and digest(src/'native_types.csv')==receipt['native_types_csv_sha256']
with (src/'native_types.csv').open() as f:
    types=[r['before'] for j,r in enumerate(csv.DictReader(f)) if r['before']==r['after'] and int(r['native_column_zero_based'])==j]
assert types.count('I')==111401 and types.count('C')==208730 and len(types)==320131
raw=load(src/'actual_native_model.json')
nv,nr=raw['variables'],raw['rows']
assert nv==len(types) and raw['quadratics']==0 and not raw['quadratic_rows']
p=ct.c_void_p; ptr=ct.byref
lib=ct.WinDLL(str(Path(os.environ['GUROBI_HOME'])/'bin/gurobi120.dll'))
env=p(); model=p()
def call(name,*args):
    code=getattr(lib,name)(*args)
    if code: raise RuntimeError((name,code))
def arr(key,t): return np.asarray(raw[key],dtype=t)
def buf(a): return p(a.ctypes.data)
obj,lb,ub,rhs,values=[arr(k,np.float64) for k in ('objective_coefficients','lower_bounds','upper_bounds','rhs','coefficients')]
starts,cols=[arr(k,np.int32) for k in ('row_starts_zero_based','columns_zero_based')]
nz=len(cols)
senses=''.join(raw['senses']).encode()
A=csr_matrix((values,cols,np.append(starts,nz)),shape=(nr,nv))
call('GRBemptyenv',ptr(env))
for k,v in ((b'Threads',4),(b'Method',2),(b'NumericFocus',3),(b'Seed',1),(b'Crossover',1),(b'BarHomogeneous',1)):
    call('GRBsetintparam',env,k,v)
for k,v in ((b'FeasibilityTol',1e-8),(b'OptimalityTol',1e-8),(b'BarConvTol',1e-8),(b'TimeLimit',7200.)):
    call('GRBsetdblparam',env,k,ct.c_double(v))
call('GRBsetstrparam',env,b'LogFile',os.fsencode(out/'gurobi.log'))
call('GRBstartenv',env)
call('GRBnewmodel',env,ptr(model),b'G2_KW08_RE70_DC_LP',nv,buf(obj),buf(lb),buf(ub),b'C'*nv,None)
call('GRBaddconstrs',model,nr,nz,buf(starts),buf(cols),buf(values),senses,buf(rhs),None)
offset=receipt['objective_constant_before_after']['after']
call('GRBsetdblattr',model,b'ObjCon',ct.c_double(offset))
call('GRBupdatemodel',model)
def integer(k):
    x=ct.c_int();call('GRBgetintattr',model,k,ptr(x));return x.value
def real(k):
    x=ct.c_double();call('GRBgetdblattr',model,k,ptr(x));return x.value
def floats(k,size):
    x=np.empty(size);call('GRBgetdblattrarray',model,k,0,size,buf(x));return x
def chars(k,size):
    a=ct.create_string_buffer(size);call('GRBgetcharattrarray',model,k,0,size,a);return a.raw
assert integer(b'NumVars')==nv and integer(b'NumConstrs')==nr and integer(b'ModelSense')==1 and real(b'ObjCon')==offset
assert chars(b'VType',nv)==b'C'*nv and chars(b'Sense',nr)==senses
for k,ref in [(b'Obj',obj),(b'LB',lb),(b'UB',ub),(b'RHS',rhs)]: assert np.array_equal(floats(k,len(ref)),ref),k
s=np.empty_like(starts); c=np.empty_like(cols); v=np.empty_like(values); count=ct.c_int()
call('GRBgetconstrs',model,ptr(count),buf(s),buf(c),buf(v),0,nr)
assert count.value==nz
B=csr_matrix((v,c,np.append(s,nz)),shape=(nr,nv))
assert (A!=B).nnz==0
gold=load(original/'G2/relaxed/profile.json')
live=dict(source_matrix_sha256=signature,case_sha256=case_sha,profile_sha256=receipt['input_profile_sha256'],model_variables=nv,
    model_rows=nr,nz=nz,integer_variables=integer(b'NumIntVars'),original_integers=types.count('I'),objective_constant=offset,
    minimize=True,rows_senses_rhs_bounds_objective_readback_equal=True,source_profile=gold,script_sha256=digest(Path(__file__)),pid=os.getpid())
publish('live_profile.json',live)
print('Prepared native LP',flush=True)
gate=out/'live_admission.json'
for _ in range(1800):
    if gate.is_file(): break
    time.sleep(1)
approval=load(gate)
assert approval['status']=='PASS' and approval['profile_sha256']==digest(out/'live_profile.json')
call('GRBoptimize',model)
status=integer(b'Status')
assert status==2 and integer(b'SolCount')>0,(status,integer(b'SolCount'))
x=floats(b'X',nv); np.save(out/'primal.npy',x)
lhs=A@x-rhs
sign=np.frombuffer(senses,dtype='S1')
worst=float(np.max(np.where(sign==b'=',abs(lhs),np.where(sign==b'<',lhs,-lhs)),initial=0))
bounds=float(max(0.,np.max(lb-x),np.max(x-ub)))
total=float(obj@x+offset)
publish('result.json',dict(status='OPTIMAL',gurobi_status=status,objective_EUR2025=total,native_objective=real(b'ObjVal'),
    max_row_violation=worst,max_bound_violation=bounds,runtime_seconds=real(b'Runtime'),primal_sha256=digest(out/'primal.npy'),
    case_sha256=case_sha,live_profile_sha256=digest(out/'live_profile.json')))
print('OPTIMAL',total,worst,bounds,flush=True)
lib.GRBfreemodel(model)
lib.GRBfreeenv(env)

