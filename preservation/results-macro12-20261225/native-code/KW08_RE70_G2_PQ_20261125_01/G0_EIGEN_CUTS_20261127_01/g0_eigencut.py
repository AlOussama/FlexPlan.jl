"""Finite-dimensional Rayleigh cuts for original annualized KW08 QCPs. No production repository edits."""
import os,sys,time,ctypes as ct
from collections import Counter
from g0_week import *
def ptr(x):return ct.c_void_p(x.ctypes.data)
def problem(label,sec=480,rounds=3):
 pm=Week(label);base,g2=pm.parents();dest=D/label/'direct';dest.mkdir(exist_ok=False)
 src=pm.base if label=='LPAC' else R/'BASE_PAIR_20261126'/'SOC-WR_angle_scaled'
 meta=J(src/'export.json');path=src/'native.mps';assert meta['native_mps_sha256']==H(path)
 assert H(src/'native_columns.csv')==pm.meta['native_columns_sha256']
 lib=ct.WinDLL(meta['solver_library']);env=ct.c_void_p();model=ct.c_void_p()
 def call(name,*args):
  code=getattr(lib,name)(*args)
  if code:raise RuntimeError(name,code)
 def integer(name):
  v=ct.c_int();call('GRBgetintattr',model,name.encode(),ct.byref(v));return v.value
 def real(name):
  v=ct.c_double();call('GRBgetdblattr',model,name.encode(),ct.byref(v));return v.value
 def vec(name,n):
  a=np.empty(n);call('GRBgetdblattrarray',model,name.encode(),0,n,ptr(a));return a
 try:
  call('GRBemptyenv',ct.byref(env))
  for k,v in [('Threads',1),('NumericFocus',2 if label=='LPAC' else 3),('Seed',1),('BarHomogeneous',1),('ScaleFlag',-1 if label=='LPAC' else 2)]:call('GRBsetintparam',env,k.encode(),v)
  for k,v in [('TimeLimit',sec),('BarQCPConvTol',1e-8),('FeasibilityTol',1e-8)]:call('GRBsetdblparam',env,k.encode(),ct.c_double(v))
  call('GRBsetstrparam',env,b'LogFile',os.fsencode(dest/'gurobi.log'));call('GRBstartenv',env);call('GRBreadmodel',env,os.fsencode(path),ct.byref(model))
  n=integer('NumVars');assert n==pm.meta['variables'] and integer('NumIntVars')==0 and integer('ModelSense')==1
  names=(ct.c_char_p*n)();call('GRBgetstrattrarray',model,b'VarName',0,n,names)
  pos=np.empty(n,dtype=np.int32);pos.fill(-1)
  for j,v in enumerate(names):pos[int(v[1:])]=j
  assert min(pos)>=0
  seen=set();events=[];seeds=[pm.mats(base),pm.mats(g2)]
  limits=Counter();audit=dest/'cut_vectors.jsonl'
  def add(h,v,single=False):
   a=np.rint(v*65536).astype('i8');a[a==0]=0
   if not np.any(a):return
   if a[np.flatnonzero(a)[0]]<0:a=-a
   key=(h,a.tobytes())
   if key in seen:return
   seen.add(key);ev=a/65536.
   c=ev**2/pm.r;offset=float(ev@pm.off@ev+c@(pm.const.reshape(168,37)[h]-pm.offr))
   coeff=(pm.A[h*37:(h+1)*37].T@c).A1 if False else np.asarray(pm.A[h*37:(h+1)*37].T@c).reshape(-1)
   sel=np.flatnonzero(coeff);cc=np.asarray(coeff[sel],dtype='d');ii=np.ascontiguousarray(pos[sel],dtype='i4')
   # Roundoff guard is for numerical search only; every candidate is separately judged on its full uncut matrix.
   call('GRBaddconstr',model,len(sel),ptr(ii),ptr(cc),ct.c_char(b'>'),ct.c_double(-offset-1e-9),('eig_%s_%d_%s'%(h+1,len(seen),'diag' if single else 'ray')).encode())
   auditfd.write(json.dumps([h+1,a.tolist(),offset,len(sel)],separators=(',',':'))+'\n')
   limits['diagonal' if single else 'ray']+=1
  # All diagonal principal minors, then eigenvectors observed at three seed mixtures.
  with audit.open('x',encoding='utf-8') as auditfd:
   for h in range(168):
    for i in range(37):
     v=np.zeros(37);v[i]=1;add(h,v,True)
   for t in [0.,.45,.85,1.]:
    dd,vs=np.linalg.eigh((1-t)*seeds[0]+t*seeds[1])
    for h in range(168):
     for j in np.flatnonzero(dd[h]<.1):add(h,vs[h,:,j])
   auditfd.flush()
   for ix in range(rounds):
    call('GRBupdatemodel',model)
    print(label,'round',ix+1,'cuts',limits,flush=True);call('GRBoptimize',model)
    st=integer('Status');count=integer('SolCount');ob=dict(round=ix+1,status=st,result_count=count,seconds=real('Runtime'),cuts=dict(limits),original_mps_sha256=pm.meta['native_mps_sha256'],solver_input_sha256=meta['native_mps_sha256'],solver_library_version=meta['solver_version'])
    if count:
     x=vec('X',n)[pos]
     with (dest/f'point_{ix+1}.npy').open('xb') as fd:np.save(fd,x)
     stats=pm.stats(x);ob.update(stats);ob['primal_sha256']=H(dest/f'point_{ix+1}.npy')
    W(dest/f'iteration_{ix+1}.json',ob);print(label,{k:v for k,v in ob.items() if k!='G0_hourly'},flush=True)
    if not count:break
    mm=pm.mats(x);dd,vs=np.linalg.eigh(mm)
    if np.min(dd)>=-1e-6:break
    before=len(seen)
    for h in range(168):
     for j in np.flatnonzero(dd[h]<-1e-7):add(h,vs[h,:,j])
    auditfd.flush()
    if len(seen)==before:break
 finally:
  if model:lib.GRBfreemodel(model)
  if env:lib.GRBfreeenv(env)
if __name__=='__main__':
 for label in sys.argv[1:] or ['LPAC','SOC']:
  try:problem(label)
  except Exception as e:
   import traceback
   print(traceback.format_exc(),flush=True)

