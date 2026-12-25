from pathlib import Path
import csv,json,math,sys,hashlib
from functools import lru_cache
import numpy as np
from scipy.sparse import csr_matrix
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
D=R/'G0_EIGEN_CUTS_20261127_01'; G=R/'GOLD_PAIR_20261126_01'; C=R/'CONFIRMED_QBOX'
def H(p):
 with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def J(p):return json.loads(Path(p).read_bytes())
def W(p,obj):
 with Path(p).open('x',encoding='utf-8') as f:json.dump(obj,f,indent=2,allow_nan=False)
def rows(p):
 with Path(p).open(encoding='utf-8-sig',newline='') as f:yield from csv.DictReader(f)
@lru_cache()
def passive():
 p=C/'AC_CASE/case.json';assert H(p)=='66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b'
 d=J(p);net=d['paper_a_network'];spec=d['paper_a_extension']['full37_specification']
 names=net['retained_physical_buses'];assert names==spec['g2_bus_order'] and len(names)==37 and not net['eliminated_physical_buses'] and not net['fixed_sources_in_network'] and not net['fixed_shunts']
 r=np.array(spec['g2_r']);assert min(r)>0 and d['baseMVA']==100 and len(d['nw'])==168
 B=np.zeros((37,37)); idx={s:j for j,s in enumerate(names)}
 for b in net['branch_primitives']:
  if b['status']!=1:continue
  k=idx[b['bus0']];j=idx[b['bus1']];z=b['v_base_kv']**2/100
  a=(-1/complex(b['r_phys']/z,b['x_phys']/z)).imag;t=b['b_siemens']*z/2
  B[k,k]+=a-t;B[j,j]+=a-t;B[j,k]-=a;B[k,j]-=a
 assert np.count_nonzero(np.triu(B,1))==52 and np.all(np.triu(B,1)<=0)
 return B,r
class Week:
 def __init__(self,label):
  self.label=label;name={'LPAC':'LPAC','SOC':'SOC-WR','QCRM':'QCRM'}[label]
  src=C/(name+'_native')
  self.base=R/'BASE_PAIR_20261126'/name if label!='QCRM' else R/'QCRM_GOLD_PAIR_01'/'BASE';self.src=src
  self.meta=J(self.base/'export.json');mp={int(z['index']):int(z['native']) for z in rows(src/'native_columns.csv')}
  assert H(src/'native_columns.csv')==self.meta['native_columns_sha256']
  n=self.meta['variables']; rr=[];cc=[];vv=[]; ids=set();const=np.zeros(6216);self.cost=np.zeros(n)
  for z in rows(src/'audit_terms.csv'):
   kind=z['metric']
   if kind not in ('G2','cost'):continue
   k=int(z['index']);a=float(z['coefficient'])
   if kind=='cost':
    if k:self.cost[mp[k]]+=a
    else:self.co=a
    continue
   j=(int(z['hour'])-1)*37+int(z['id'])-1
   if k:rr.append(j);cc.append(mp[k]);vv.append(a)
   else:const[j]=a;ids.add(j)
  assert ids==set(range(6216)) and len(rr)==67796
  self.A=csr_matrix((vv,(rr,cc)),shape=(6216,n));self.const=const
  B,self.r=passive();self.off=B.copy();np.fill_diagonal(self.off,0);self.offr=self.off@self.r;self.B=B
 def mats(self,x):
  m=(self.A@x+self.const).reshape(168,37)
  M=np.broadcast_to(self.off,(168,37,37)).copy();i=np.arange(37);M[:,i,i]=(m-self.offr)/self.r
  assert np.max(abs((M@self.r)-m))<1e-8
  return M
 def stats(self,x):
  eig=np.linalg.eigvalsh(self.mats(x))[:,0];j=int(np.argmin(eig))
  return dict(original_cost_EUR=float(math.fsum([self.co,*np.multiply(self.cost[x!=0],x[x!=0])])),minimum_G0_eigenvalue=float(eig[j]),worst_hour=j+1,G0_failed_hours=int(np.sum(eig< -1e-6)),G0_hourly=eig.tolist())
 def parents(self):
  if self.label=='LPAC':a,b=G/'LPAC_BASE_polished',G/'LPAC_G2_polished'
  elif self.label=='SOC':a,b=G/'SOC_BASE_mix',G/'SOC_G2_polished'
  else:return None
  ap=a/'native_primal.npy';bp=b/'native_primal.npy'
  pins={'LPAC':['3ccad5083e4e44c12ba297045c58899c30c03f56613b409fd2b414988c602a9c','adfd63676c9b78dfeab36cb520b01e4008b1639726e00f19093bf84e63b8cf46'],'SOC':['750f935134782c4d0d94b7d05e4e28453fe68bbb65ce35d0465f6cfa93ec7ba9','d3321c8277c29c92566ea3b59ce19956eaf19942f0dffbec2ad3b3713703c972']}
  assert [H(ap),H(bp)]==pins[self.label]
  return np.load(ap),np.load(bp)
 def mix(self):
  x,y=self.parents();A=self.mats(x);B=self.mats(y);lo=0.;hi=1.
  assert np.linalg.eigvalsh(B)[:,0].min()>-1e-8
  for i in range(45):
   mid=(lo+hi)/2; eig=np.linalg.eigvalsh((1-mid)*A+mid*B)[:,0].min()
   if eig>=-1e-11:hi=mid
   else:lo=mid
  t=min(1.,hi+1e-6);z=x+t*(y-x)
  return t,z
def main():
 D.mkdir(exist_ok=True)
 for label in ('LPAC','SOC'):
  o=D/label;o.mkdir(exist_ok=True);w=Week(label);a,b=w.parents();t,z=w.mix()
  p=o/'segment_primal.npy'
  with p.open('xb') as fd:np.save(fd,z,allow_pickle=False)
  ob={'scope':'numerical G0 check on actual 168-hour source matrices; original full power-model replay pending','case_sha256':w.meta['case_sha256'],'source_terms_sha256':H(w.src/'audit_terms.csv'),'primal_sha256':H(p),'segment_fraction_G2':t,'BASE':w.stats(a),'G2':w.stats(b),'segment':w.stats(z)}
  W(o/'segment_strength.json',ob);print(label,t,[(k,ob[k]['original_cost_EUR'],ob[k]['minimum_G0_eigenvalue'],ob[k]['G0_failed_hours']) for k in ('BASE','G2','segment')],flush=True)
if __name__=='__main__':main()

