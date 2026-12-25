import collections,csv,hashlib,json,math,sys
from pathlib import Path
import numpy as np
here=Path(__file__).resolve().parent;r=here.parent;src=r/'CONFIRMED_QBOX/QCRM_native';old=here/sys.argv[1];out=here/sys.argv[2];out.mkdir(exist_ok=False)
def h(p):
 with p.open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()
def rows(p):
 with p.open(newline='') as f:yield from csv.DictReader(f)
pin=json.loads((old/'outcome.json').read_bytes());x=np.load(old/'native_primal.npy');assert h(old/'native_primal.npy')==pin['native_primal_sha256']
mp={int(z['index']):int(z['native']) for z in rows(src/'native_columns.csv')};weight={}
for z in rows(src/'audit_terms.csv'):
 if z['metric']=='wind_pv' and int(z['index']):weight[mp[int(z['index'])]]=float(z['coefficient'])
loc={};inst={};md=json.loads((r/'CONFIRMED_QBOX/AC_CASE/case.json').read_bytes());ns=md['nw']['1'];busmap={b['name']:b['index'] for b in ns['bus'].values()}
for z in rows(src/'terminal_coordinates.csv'):
 t=z['type'];i=int(z['p_index'])
 if t not in ('gen','added') or not i:continue
 u=ns['gen'][z['id']]['gen_bus'] if t=='gen' else busmap[z['id'].rsplit(' ',1)[0]]
 loc[mp[i]]=(int(z['hour']),u,z['id'])
 if t=='added':inst[mp[int(z['online_index'])]]=z['id']
cols={k:{} for k in set(loc)|set(inst)};N=1000000;activity=np.zeros(N);rhs=np.zeros(N);sense=np.zeros(N,dtype=np.int8);lb=np.zeros(len(x));ub=np.full(len(x),np.inf);obj=np.zeros(len(x))
with (src/'native.mps').open('rb') as f:
 for line in f:
  if not line.startswith(b' '):
   sec=line.split()[0]
   if sec==b'QCMATRIX':break
  else:
   k=line.split()
   if sec==b'ROWS' and k[1].startswith(b'R'):sense[int(k[1][1:])]={b'E':1,b'G':2,b'L':3}[k[0]]
   elif sec==b'COLUMNS':
    col=int(k[0][1:])
    if k[1]==b'OBJ':obj[col]=float(k[2])
    if not k[1].startswith(b'R'):continue
    j=int(k[1][1:]);v=float(k[2]);activity[j]+=v*x[col]
    if col in cols:cols[col][j]=v
   elif sec==b'RHS' and k[1].startswith(b'R'):rhs[int(k[1][1:])]=float(k[2])
   elif sec==b'BOUNDS':
    col=int(k[2][1:])
    if k[0]==b'LO':lb[col]=float(k[3])
    elif k[0]==b'UP':ub[col]=float(k[3])
    elif k[0]==b'FX':ub[col]=lb[col]=float(k[3])
    elif k[0]==b'MI':lb[col]=-np.inf
    elif k[0]==b'FR':lb[col]=-np.inf;ub[col]=np.inf
caps=[];capcost=0.
for k,uid in inst.items():
 if any(sense[q]==1 for q in cols[k]):continue
 maxstep=ub[k]-x[k]
 for q,v in cols[k].items():
  inc=-v if sense[q]==2 else v
  if inc>0:
   slack=activity[q]-rhs[q] if sense[q]==2 else rhs[q]-activity[q]
   maxstep=min(maxstep,max(0.,(slack-1e-6)/inc))
 step=min(8.,maxstep*.80)
 if step<1e-6:continue
 caps.append([uid,k,step]);capcost+=obj[k]*step*1048576.;x[k]+=step
 for q,v in cols[k].items():activity[q]+=v*step
print('expanded source investments',len(caps),capcost,flush=True)
up=collections.defaultdict(list);dn=collections.defaultdict(list)
for i,c in cols.items():
 if i not in loc:continue
 hr,bus,uid=loc[i]; signature=(hr,bus,tuple(sorted((j,v) for j,v in c.items() if sense[j]==1)))
 if weight.get(i,0)>0 and ub[i]>x[i]+1e-9:up[signature].append(i)
 if i not in weight and lb[i]<x[i]-1e-9:dn[signature].append(i)
add=0.;changes=[];delta_cost=0.;target=101.
for group in sorted(set(up)&set(dn)):
 for i in up[group]:
  for j in dn[group]:
   if add>=target-1e-8:break
   diff=dict(cols[i])
   for q,v in cols[j].items():diff[q]=diff.get(q,0)-v
   maxstep=min((ub[i]-x[i]),x[j]-lb[j])
   for q,v in diff.items():
    if v==0:continue
    assert sense[q] in (2,3)
    increase=-v if sense[q]==2 else v
    if increase>0:
     slack=activity[q]-rhs[q] if sense[q]==2 else rhs[q]-activity[q]
     maxstep=min(maxstep,max(0.,(slack-1e-9)/increase))
   t=min(maxstep*.9,(target-add)/weight[i])
   if t<=1e-9:continue
   x[i]+=t;x[j]-=t;add+=weight[i]*t;delta_cost+=(obj[i]-obj[j])*t*1048576.
   for q,v in diff.items():activity[q]+=v*t
   changes.append(dict(hour=group[0],bus=group[1],increase=loc[i][2],decrease=loc[j][2],i=i,j=j,pu=t,added_renewable_MWh=weight[i]*t))
 if add>=target-1e-8:break
receipt=dict(source_native_primal_sha256=pin['native_primal_sha256'],original_mps_sha256=h(src/'native.mps'),same_bus_swaps=changes,additional_wind_pv_MWh=add,capital_additions=caps,annualized_CAPEX_delta_EUR=capcost,original_objective_delta_EUR=delta_cost+capcost)
(out/'analytic_swaps.json').write_text(json.dumps(receipt,indent=2));print('mw h',add,'changes',len(changes),'dcost',delta_cost,flush=True)
if add<99.9:sys.exit(2)
np.save(out/'native_primal.npy',x)
with (out/'primal.csv').open('w',newline='') as f:
 w=csv.writer(f);w.writerow(['index','value']);w.writerows((k,x[v]) for k,v in mp.items())
o=dict(termination='ANALYTIC_SAME_BUS_REDISPATCH',result_count=1,case_sha256=pin['case_sha256'],mps_sha256=h(src/'native.mps'),primal_sha256=h(out/'primal.csv'),native_primal_sha256=h(out/'native_primal.npy'),parent_outcome_sha256=h(old/'outcome.json'))
(out/'outcome.json').write_text(json.dumps(o,indent=2))
