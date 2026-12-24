from pathlib import Path
import csv, json, collections, struct, hashlib, math, sys, bisect
from fractions import Fraction as F
from functools import lru_cache
from array import array
import numpy as np
from scipy.sparse import coo_matrix
r=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
f=r/'CONFIRMED_QBOX';g=r/'GOLD_PAIR_20261126_01'; qdir=r/'QCRM_GOLD_PAIR_01'
def sha(p):
 with p.open('rb') as fd:return hashlib.file_digest(fd,'sha256').hexdigest()
def csvs(p):
 with p.open(encoding='utf-8-sig') as fd:yield from csv.DictReader(fd)
def J(p):return json.loads(p.read_bytes())
def parse(p,num,lin=True):
 ids={}; sense=[]; rhs=[]; qc={}; col=array('i'); rr=array('i'); vals=array('d'); lo=np.zeros(num);hi=np.full(num,np.inf); names=[]
 with p.open('rb') as fd:
  for l in fd:
   t=l.split()
   if not l[:1].isspace():
    sec=t[0]
    if sec==b'QCMATRIX':co=ids[t[1]];qc[co]=[]
    continue
   if sec==b'ROWS':
    s,k=t;ids[k]=len(rhs);rhs.append(0.);sense.append(s);names.append(k)
   elif sec==b'COLUMNS':
    v=int(t[0][1:])
    for k,z in zip(t[1::2],t[2::2]):
     coeff=float(z)
     if coeff:col.append(v);rr.append(ids[k]);vals.append(coeff)
   elif sec==b'RHS':
    for k,z in zip(t[1::2],t[2::2]):rhs[ids[k]]=float(z)
   elif sec==b'BOUNDS':
    ty,_,n,*z=t;j=int(n[1:]);a=float(z[0]) if z else 0.
    assert ty in (b'FR',b'MI',b'PL',b'LO',b'UP',b'FX')
    if ty in (b'FR',b'MI'):lo[j]=-np.inf
    if ty in (b'FR',b'PL'):hi[j]=np.inf
    if ty in (b'LO',b'FX'):lo[j]=a
    if ty in (b'UP',b'FX'):hi[j]=a
   elif sec==b'QCMATRIX':qc[co].append((int(t[0][1:]),int(t[1][1:]),float(t[2])))
 A=coo_matrix((np.frombuffer(vals,'d'),(np.frombuffer(rr,'i'),np.frombuffer(col,'i'))),shape=(len(rhs),num)).tocsr()
 assert A.nnz==len(vals)
 return A,sense,rhs,qc,lo,hi,names
def row(A,j):
 a,b=A.indptr[j:j+2];return tuple(A.indices[a:b]),tuple(A.data[a:b])
def fp(c,v,s,b):
 return hashlib.sha256(s+struct.pack('<d',b)+np.asarray(c,dtype='<i4').tobytes()+np.asarray(v,dtype='<f8').tobytes()).digest()
P=[f/'SOC-WR_native',f/'QCRM_native']
def terms(p):return tuple(csvs(p/'terminal_coordinates.csv'))
S,Q=[terms(p) for p in P]
soc0=[min(int(z['p_index']) for z in S if int(z['hour'])==h and z['type']=='branch')-142 for h in []]
mins=lambda t:{h:min(v) for h,v in ((k,[int(z['p_index']) for z in v]) for k,v in iter_groups(t).items())}
def iter_groups(t):
 d=collections.defaultdict(list)
 for z in t:
  if z['type']=='branch':d[int(z['hour'])].append(z)
 return d
sm=mins(S);qm=mins(Q)
starts=sorted(v-142 for v in sm.values());qstarts=sorted(v-476 for v in qm.values())
assert len(starts)==168 and min(starts)==0 and [b-a for a,b in zip(starts,qstarts)]==[334*i for i in range(168)]
sn=445795;qn=501907
mp=np.arange(sn,dtype=np.int32)
for k,start in enumerate(starts):
 end=starts[k+1] if k+1<len(starts) else sn
 mp[start:start+141]+=334*k+74;mp[start+141:end]+=334*(k+1)
assert max(mp)==qn-1
for z,v in zip(S,Q,strict=True):
 for k in z:
  if k.endswith('_index'):
   i,j=int(z[k]),int(v[k]);assert ((i==j==0) or (j==mp[i-1]+1))
  else:assert z[k]==v[k]
del S,Q
s,sse,sb,sqc,slo,shi,snames=parse(P[0]/'native.mps',533155)
q,qse,qb,qqc,qlo,qhi,qnames=parse(P[1]/'native.mps',501907)
print('PARSED',s.shape,q.shape,len(sqc),len(qqc),flush=True)
want={}; links={}; ratios=[]
for j in range(s.shape[0]):
 if j in sqc:continue
 a,b=row(s,j)
 if a and a[-1]>=sn:
  assert len(a)<=4 and sse[j]==b'E'
  for i in a:
   if i>=sn:links.setdefault(i,[]).append(j)
  continue
 key=fp(mp[np.array(a,dtype='i4')],b,sse[j],sb[j])
 want[key]=want.get(key,0)+1
tot=sum(want.values()); deficit=want.copy()
for j in range(q.shape[0]):
 if j in qqc:continue
 a,b=row(q,j);key=fp(a,b,qse[j],qb[j])
 if key in deficit:
  deficit[key]-=1
  if deficit[key]==0:del deficit[key]
print('COMMON',tot,'deficit',sum(deficit.values()),'boundmismatch',np.count_nonzero(qlo[mp]<slo[:sn]),np.count_nonzero(qhi[mp]>shi[:sn]),flush=True)
assert not deficit and (qlo[mp]>=slo[:sn]).all() and (qhi[mp]<=shi[:sn]).all()
for j in [min(sqc),list(sqc)[17472]]:
 print('BRIDGE',snames[j],sqc[j],[(snames[k],row(s,k),sb[k]) for a,_,_ in sqc[j] for k in links[a]],flush=True)
print('QQ',[ (qnames[k],ls,row(q,k),qb[k]) for k,ls in list(qqc.items())[:2]],flush=True)
from itertools import combinations_with_replacement
@lru_cache(maxsize=50000)
def rat(z):return F(float(z))
def idxcol(A):
 return A.tocsc()
qcsc=q.tocsc()
def rowsat(c):return qcsc.indices[qcsc.indptr[c]:qcsc.indptr[c+1]]
def getlin(j,c):
 a,z=row(q,j);w={int(i):rat(v) for i,v in zip(a,z)};sg=w.pop(c)
 assert qse[j]==b'E' and qb[j]==0 and sg
 return {int(i):-v/sg for i,v in w.items()}
def polyadd(d,k,v):
 if v:d[k]=d.get(k,F(0))+v
def sq(poly,vec,mult=1):
 for i,a in vec.items():
  for j,b in vec.items():polyadd(poly,tuple(sorted((i,j))),mult*a*b)
def getaux(c):return links[c]
Qthermal={};deps={};cx={}
for j,terms0 in qqc.items():
 diag=[i for i,k,v in terms0 if i==k];cross=[(i,k,v) for i,k,v in terms0 if i!=k]
 if len(diag)==2 and not cross:
  assert not row(q,j)[0] and all(v==1 for i,k,v in terms0) and qse[j]==b'L'
  Qthermal[tuple(sorted(diag))]=rat(qb[j]);continue
 if not cross:continue
 assert len(cross)==2 and cross[0]==(cross[1][1],cross[1][0],cross[1][2]) and list(x[2] for x in cross)==[-.5,-.5] and all(v==1 for i,k,v in terms0 if i==k) and qse[j]==b'L' and qb[j]==0 and not row(q,j)[0]
 wf,cc=sorted(cross[0][:2]); p,vq=diag
 jt=[k for k in rowsat(cc) if qse[k]==b'E'];assert len(jt)==1
 curr=getlin(jt[0],cc)
 branches=[]
 for e in [p,vq]:
  ls=[k for k in rowsat(e) if qse[k]==b'E' and wf in row(q,k)[0] and len(row(q,k)[0])<=4 and k!=jt[0]]
  assert len(ls)==1,(e,ls)
  branches.append(getlin(ls[0],e))
 cP,cQ=branches
 i0=bisect.bisect_right(qstarts,wf)-1; qstart=qstarts[i0]
 cr=next(i for i in cP if 111<=i-qstart<163);ci=next(i for i in cP if 163<=i-qstart<215)
 wt=next(i for i in curr if 74<=i-qstart<111 and i!=wf)
 co={}
 for e,c in curr.items():
  if e in diag:
   ve=cP if e==p else cQ
   for y,z in ve.items():polyadd(co,y,c*z)
  else:polyadd(co,e,c)
 beta=co[wt];assert beta>0
 pol={};sq(pol,cP);sq(pol,cQ)
 for i,v in co.items():polyadd(pol,tuple(sorted((wf,i))),-v)
 for a,b,v in [(cr,cr,-beta),(ci,ci,-beta),(wf,wt,beta)]:polyadd(pol,tuple(sorted((a,b))),v)
 absbox=lambda k:max(abs(rat(qlo[k])),abs(rat(qhi[k])))
 eps=sum(abs(v)*absbox(i)*absbox(k) for (i,k),v in pol.items() if v)/beta
 deps[tuple(sorted((cr,ci)))]=(wf,wt,eps)
 assert qlo[wf]>0 and qlo[wt]>0
print('QCRM-ELIMINATION',len(deps), 'maxDetEpsilon',float(max(v[2] for v in deps.values())), 'strictIdentity',sum(int(v[2]==0) for v in deps.values()),flush=True)
# Support directions are the ACTUAL dyadic coefficients in the two outer files.
def support(p):
 cnt=collections.Counter(); selected={}
 with p.open('rb') as fd:
  for l in fd:
   if not l[:1].isspace():
    sec=l.split()[0]
    if sec==b'RHS':break
    continue
   if sec!=b'COLUMNS' or b'qc' not in l:continue
   t=l.split();i=int(t[0][1:])
   for rr,v in zip(t[1::2],t[2::2]):
    if rr.startswith(b'qc'):selected.setdefault(rr,{})[i]=rat(v)
 return selected
for key in ['BASE','G2']:
 dire=support(g/('SOC_'+key+'_outer')/'native.mps')
 assert len(dire)==26208
 slack=[];th=[];fails=[];fth=[];minpr=[math.inf,math.inf]
 for j,tr in sqc.items():
  orig=snames[j];w=dire[orig];head=tr[0][0];tail=[i for i,_,v in tr if v==-1]
  assert tr[0]==(head,head,1.) and w[head]==1 and set(w).issubset(set(tail+[head]))
  norm2=sum(v*v for i,v in w.items() if i!=head);assert norm2<=1
  if len(tail)==2:
   jl,=links[head];a,v=row(s,jl);assert a==(head,) and v==(-1.,) and sse[jl]==b'E';rad=-rat(sb[jl])
   cc=[]
   for h in tail:
    jl,=links[h];a,v=row(s,jl);assert len(a)==2 and a[1]==h and v==(1.,-1.) and sb[jl]==0 and sse[jl]==b'E'
    cc.append(mp[a[0]])
   rr=Qthermal[tuple(sorted(cc))];gap=rad**2-norm2*rr
   # Bound linear form also by product of actual QCRM p/q explicit intervals.
   box=sum(max(-w.get(h,F(0))*rat(qlo[c]),-w.get(h,F(0))*rat(qhi[c])) for h,c in zip(tail,cc))
   if gap<0 and box>rad:fth.append((orig,float(gap),float(box-rad),float(norm2)))
   th.append(gap)
  else:
   assert len(tail)==3; js=links[head];assert len(js)==2 and js==links[tail[0]]
   hats=[]
   for jj in js:
    a,v=row(s,jj);assert len(a)==3 and a[1:]==(head,tail[0]) and v[0]==-v[1] and abs(v[2])==v[0] and sb[jj]==0 and sse[jj]==b'E'
    hats.append((mp[a[0]],v[2]))
   assert hats[0][1]==-hats[1][1]
   cc=[]
   for h in tail[1:]:
    jl,=links[h];a,v=row(s,jl);assert len(a)==2 and a[1]==h and v==(1.,-1.) and sb[jl]==0 and sse[jl]==b'E'
    cc.append(mp[a[0]])
   wf,wt,eps=deps[tuple(sorted(cc))]
   assert set([wf,wt])==set(t[0] for t in hats)
   minhead=(rat(qlo[wf])+rat(qlo[wt]))/2
   gap=(1-norm2)*minhead**2-norm2*eps
   if gap<0:fails.append((orig,float(gap),float(norm2),float(eps)))
   slack.append(gap)
 print('OUTER-IMPLICATION',key,'voltage',len(slack),'thermal',len(th),'min margins squared',float(min(slack)),float(min(th)),'fail',len(fails),len(fth),fails[:4],fth[:4],flush=True)
