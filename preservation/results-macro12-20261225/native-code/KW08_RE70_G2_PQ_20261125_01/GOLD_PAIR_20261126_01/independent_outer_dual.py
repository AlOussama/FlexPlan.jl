"""Offline Lagrange lower bound for the archived MPS read as IEEE binary64 data.
All sign tests, domain propagation and certified currency use exact rational arithmetic.
No solver is imported or called. Each model/dual archive must be closed and pinned.
"""
from array import array
from fractions import Fraction
from functools import lru_cache
import hashlib,json,math,sys
from pathlib import Path
import numpy as np
from scipy.sparse import coo_matrix
r=Path(__file__).resolve().parent
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def load(p):return json.loads(p.read_bytes())
@lru_cache(maxsize=250000)
def exact(z):return Fraction(float(z))
def parse(f,n):
    rowids={};senses=array('b');rs=array('i');cs=array('i');vs=array('d');right=array('d')
    lo=np.zeros(n);hi=np.full(n,np.inf);c=np.zeros(n);const=0;seen=np.zeros(n,bool)
    with f.open('rb') as stream:
        for line in stream:
            if not line[:1].isspace():
                section=line.split()[0];assert section!=b'QCMATRIX';continue
            t=line.split()
            if section==b'ROWS':
                so,tag=t
                if so==b'N':assert tag==b'OBJ';continue
                assert tag not in rowids;rowids[tag]=len(right)
                senses.append({b'G':1,b'L':-1,b'E':0}[so]);right.append(0.)
            elif section==b'COLUMNS':
                col=int(t[0][1:]);seen[col]=True
                for tag,s in zip(t[1::2],t[2::2]):
                    v=float(s)
                    if tag==b'OBJ':c[col]=v
                    elif v:rs.append(rowids[tag]);cs.append(col);vs.append(v)
            elif section==b'RHS':
                for tag,s in zip(t[1::2],t[2::2]):
                    if tag==b'OBJ':const=-float(s)
                    else:right[rowids[tag]]=float(s)
            elif section==b'BOUNDS':
                k,_,x,*v=t;col=int(x[1:]);v=float(v[0]) if v else 0.
                if k in (b'FR',b'MI'):lo[col]=-np.inf
                if k in (b'FR',b'PL'):hi[col]=np.inf
                if k in (b'FX',b'LO'):lo[col]=v
                if k in (b'FX',b'UP'):hi[col]=v
                assert k in (b'FR',b'PL',b'MI',b'FX',b'LO',b'UP')
    assert seen.all()
    A=coo_matrix((np.frombuffer(vs,'d'),(np.frombuffer(rs,'i'),np.frombuffer(cs,'i'))),shape=(len(right),n)).tocsr()
    assert A.nnz==len(vs) # no hidden duplicate consolidation
    return A,np.frombuffer(right,'d'),np.frombuffer(senses,'b'),lo,hi,c,const
def infer(A,b,se,lo,hi):
    """Only fill previously infinite coordinates. Each newly inferred lower/upper
    endpoint is rounded outwards, on a dyadic grid, before feeding other rows."""
    starts=A.indptr; cols=A.indices; val=A.data;rows=np.repeat(np.arange(len(b)),np.diff(starts))
    pos=val>0; history=[]
    for turn in range(32):
        before=np.count_nonzero(~np.isfinite(lo))+np.count_nonzero(~np.isfinite(hi))
        for sign in [1,-1]: # sign*row >= sign*b
            positive=pos if sign==1 else ~pos
            # Upper bounds of OTHER contributions yield a valid bound by isolation.
            other=np.where(positive,hi[cols],lo[cols])
            missing=~np.isfinite(other)
            count=np.bincount(rows,weights=missing.astype('d'),minlength=len(b))
            target=np.where(positive,~np.isfinite(lo[cols]),~np.isfinite(hi[cols]))
            ok=target & (se[rows]*sign>=0) & (count[rows]<=missing.astype('i'))
            selected=np.unique(rows[ok])
            for j in selected[np.argsort(starts[selected+1]-starts[selected])]:
                begin,end=starts[j:j+2]; terms=[]
                for it in range(begin,end):
                    k=cols[it];a=sign*val[it]
                    if (a>0 and not np.isfinite(lo[k])) or (a<0 and not np.isfinite(hi[k])):
                        terms.append((it,k,a))
                if not terms:continue
                total=exact(0);nopen=0
                for it in range(begin,end):
                    k=cols[it];a=sign*val[it];v=hi[k] if a>0 else lo[k]
                    if np.isfinite(v):total+=exact(a)*exact(v)
                    else:nopen+=1
                for it,k,a in terms:
                    v=hi[k] if a>0 else lo[k]
                    if np.isfinite(v):
                        if nopen:continue
                        other=total-exact(a)*exact(v)
                    else:
                        if nopen!=1:continue
                        other=total
                    edge=(sign*exact(b[j])-other)/exact(a)
                    coarse=(math.floor(edge*1024) if a>0 else math.ceil(edge*1024))
                    # Integer bound is <= 2^53 so float(q / 1024) is exact.
                    if abs(coarse)>2**53:continue
                    if a>0:lo[k]=coarse/1024
                    else:hi[k]=coarse/1024
        after=np.count_nonzero(~np.isfinite(lo))+np.count_nonzero(~np.isfinite(hi))
        history.append((int(before),int(after)));assert np.all(lo<=hi)
        if after==before or after==0:break
    return history
def main(tag,preview=False,run_alias=None):
    fold=r/tag;form=load(fold/'independent_outer_formulation_math.json');assert form['original_native_binary64_outer']
    file=fold/'native.mps';meta=load(fold/'export.json');assert sha(file)==form['outer_sha256']==meta['native_mps_sha256']
    rundir=r/run_alias if run_alias else fold
    op=rundir/'outcome.json'
    if not preview:
        state=load(op)
        assert state['mps_sha256']==form['outer_sha256'] and state['objective_kind']=='outer_lp_lower_bound'
        rec=dict(reviewer='/root/math_r',script_sha256=sha(Path(__file__)),original_native_mps_sha256=form['original_sha256'],outer_sha256=form['outer_sha256'],outer_review_sha256=sha(fold/'independent_outer_formulation_math.json'),outcome_sha256=sha(op),status=state['termination'],backend={'ObjBound':state.get('ObjBound'),'ObjBoundC':state.get('ObjBoundC'),'ObjVal_EUR':state.get('annualized_EUR2025'),'DualVio':state.get('DualVio'),'ComplVio':state.get('ComplVio')},objective_divisor=meta['objective_divisor'])
        assert meta['objective_divisor']==1048576.
        dual=rundir/'lp_duals.npz'
        if not dual.is_file():
            rec['class']='NO_ARCHIVED_DUAL_VECTOR'
            # A numerical native best bound, if reported, carries solver tolerances.
            nums=[v for v in (state.get('ObjBoundC'),state.get('ObjBound')) if isinstance(v,(float,int)) and abs(v)<1e90]
            rec['backend_numerical_bound_EUR_only']=min(nums)*1048576 if nums else None
            store(rundir,rec);return
    A,b,se,lo,hi,c,co=parse(file,meta['variables'])
    history=infer(A,b,se,lo,hi)
    if preview:
        print('domains',tag,history,'last',sum(~np.isfinite(lo)),sum(~np.isfinite(hi)),flush=True);return
    assert state.get('dual_archive_sha256')==sha(dual)
    with np.load(dual,allow_pickle=False) as z:pi=np.asarray(z['Pi']);rc=np.asarray(z['RC'])
    assert len(pi)==len(b) and len(rc)==A.shape[1] and np.all(np.isfinite(pi)) and np.all(np.isfinite(rc))
    rec.update(dual_sha256=sha(dual),domain_progression=history,remaining_infinite_lower=int(sum(~np.isfinite(lo))),remaining_infinite_upper=int(sum(~np.isfinite(hi))))
    rec['max_native_RC_identity_error_before_sign_projection']=float(np.max(np.abs(c-A.T@pi-rc)))
    mask=se*pi<0;rec['clamped_wrong_sign_multipliers']=int(mask.sum());rec['max_raw_multiplier_sign_violation']=float(np.max(abs(pi[mask]),initial=0))
    pi=pi.copy();pi[mask]=0
    # lambda is dual sign-compatible for a minimization. With residual z=c-A^T
    # lambda, any feasible point costs at least c0 + b^T lambda + sum inf z_j x_j.
    val=exact(co);res=[exact(q) for q in c]
    for row in np.flatnonzero(pi):
        h=exact(pi[row]);val+=exact(b[row])*h
        aa,bb=A.indptr[row:row+2]
        for it in range(aa,bb):
            j=A.indices[it];res[j]-=h*exact(A.data[it])
    missing=[];nz=0;corr=exact(0)
    for j,x in enumerate(res):
        if not x:continue
        nz+=1;end=lo[j] if x>0 else hi[j]
        if not np.isfinite(end):missing.append((j,float(x)))
        else:corr+=x*exact(end)
    rec.update(nonzero_exact_stationarity_residuals=nz,unbounded_support_count=len(missing),example_unbounded_support=missing[:8],weighted_rhs=round(float(val),9),finite_box_contribution=round(float(corr),9))
    if missing:
        rec['class']='NO_FINITE_CERTIFICATE_FROM_THIS_DUAL';rec['exact_bound_EUR_floor']=None
    else:
        absolute=(val+corr)*1048576
        rec.update(classification='EXACT_LAGRANGE_LOWER_FOR_ORIGINAL_BINARY64_QCP',exact_bound_EUR_floor=math.floor(absolute),exact_bound_numerator=str(absolute.numerator),exact_bound_denominator=str(absolute.denominator))
    store(rundir,rec)
def store(folder,data):
    path=folder/'independent_outer_cost_bound.json';path.write_text(json.dumps(data,indent=2)+'\n',encoding='utf8')
    print(folder.name,path.name,sha(path),data.get('class',data.get('classification')),data.get('exact_bound_EUR_floor'),flush=True)
if __name__=='__main__':main(sys.argv[1], '--domains' in sys.argv, None if len(sys.argv)<3 or sys.argv[2]=='--domains' else sys.argv[2])

