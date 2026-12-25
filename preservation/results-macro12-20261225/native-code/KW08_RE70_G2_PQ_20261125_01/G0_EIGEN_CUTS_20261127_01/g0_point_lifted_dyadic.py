from g0_week import *
from fractions import Fraction as F
from collections import defaultdict
from datetime import datetime, timezone

def de(z):
 a,b=float(z).as_integer_ratio()
 return a,b.bit_length()-1
@lru_cache(65536)
def cc(t):return de(float(t))
def main():
 tag,folder=sys.argv[1:3];folder=Path(folder);w=Week(tag);method=sys.argv[3];assert method in ('BASE','G2','G0');src=w.src if method=='G2' else w.base
 orig=src/'native.mps';meta=J(src/'export.json');point=folder/'native_primal.npy';x=np.load(point)
 assert H(orig)==meta['native_mps_sha256'] and x.shape==(meta['variables'],) and np.isfinite(x).all()
 mp={int(v['index']):int(v['native']) for v in rows(w.src/'native_columns.csv')}
 assert set(mp)==set(range(1,len(mp)+1)) and len(set(mp.values()))==len(mp) and max(mp.values())<len(x)
 if (folder/'primal.csv').is_file():
  ct=0
  for z in rows(folder/'primal.csv'):
   ct+=1;assert int(z['index'])==ct and float(z['value'])==x[mp[ct]]
  assert ct==len(mp)
 xx=[de(z) for z in x];K=max(512,3*max(e for _,e in xx)+128)
 def en(a,e):
  if not a:return 0
  assert K>=e
  return a<<(K-e)
 def u(a):return float(F(a,1<<K))
 # Each MPS coefficient and primal coordinate is interpreted as its exact native binary64 dyad.
 lookup={};names=[];senses=[];qidx=set();angles=set();lower=[0]*len(x);upper=[None]*len(x)
 with orig.open('rb') as f:
  for line in f:
   s=line.split()
   if not s or s[0].startswith(b'*'):continue
   if not line[:1].isspace():
    section=s[0]
    if section==b'COLUMNS':ac=[0]*len(names)
    elif section==b'QCMATRIX':pos=lookup[s[1]];qidx.add(pos)
    continue
   if section==b'ROWS':
    sense,name=s;assert name not in lookup;lookup[name]=len(names);names.append(name);senses.append(sense)
   elif section==b'COLUMNS':
    a,e=xx[int(s[0][1:])]
    for key,t in zip(s[1::2],s[2::2]):
     j=lookup[key];b,g=cc(t);ac[j]+=en(a*b,e+g)
     if abs(float(t))==1.633123935319537e16:angles.add(j)
   elif section==b'QCMATRIX':
    a,e=xx[int(s[0][1:])]
    for col,t in zip(s[1::2],s[2::2]):
     b,g=xx[int(col[1:])];c,h=cc(t);ac[pos]+=en(a*b*c,e+g+h)
   elif section==b'RHS':
    for key,t in zip(s[1::2],s[2::2]):ac[lookup[key]]-=en(*cc(t))
   elif section==b'BOUNDS':
    typ=s[0];i=int(s[2][1:]);z=en(*cc(s[3])) if len(s)==4 else None
    if typ==b'FX':lower[i]=upper[i]=z
    elif typ==b'UP':upper[i]=z
    elif typ==b'LO':lower[i]=z
    elif typ==b'FR':lower[i]=upper[i]=None
    elif typ==b'MI':lower[i]=None
    elif typ==b'PL':upper[i]=None
    else:raise ValueError(s)
 def signed(j):
  val=ac[j];sense=senses[j]
  if sense==b'E':return -abs(val)
  if sense==b'G':return val
  assert sense==b'L';return -val
 qcount=len(qidx);wc=[0,None];wl=[0,None]
 for j,s in enumerate(senses):
  if s==b'N':continue
  out=wc if j in qidx else wl;v=-signed(j)
  if v>out[0]:out[:]=[v,names[j].decode()]
 xexact=[en(a,e) for a,e in xx]
 vb=max(max((a-b for a,b in zip(lower,xexact) if a is not None),default=0),max((b-a for a,b in zip(upper,xexact) if a is not None),default=0),0)
 obid=[j for j,s in enumerate(senses) if s==b'N'];assert len(obid)==1
 originalcost=F(ac[obid[0]],1<<K)*F(meta['objective_divisor'])
 rebuilt=sum((F(w.cost[j])*F(x[j]) for j in np.flatnonzero(w.cost)),F(w.co))
 assert abs(float(rebuilt-originalcost))<.05
 signed_angle=[signed(j) for j in angles];g2=[]
 if method=='G2':
  g2=[signed(lookup[z['mps_row'].encode()]) for z in rows(w.base/'removed_g2_rows.csv')]
  assert len(g2)==6216
 if tag=='QCRM':assert len(angles)==17472 and qcount==41160
 # Accumulate source terminal KCL and energy with exact dyadic sums.
 case=J(C/'AC_CASE/case.json');nw=case['nw'];raw=Path('D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv/generators.csv')
 assert H(raw)=='20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8'
 assets={v['name']:v for v in rows(raw)};bid={b['name']:k for k,b in nw['1']['bus'].items()}
 re={'solar','onwind','offwind-ac','offwind-dc'};loads=0;gen=0;nre=0;bal=defaultdict(lambda:[0,0])
 for h,net in nw.items():
  assert net['baseMVA']==100 and net['time_elapsed']==1 and not net['switch'] and not net['shunt']
  for z in net['load'].values():
   p=en(*de(z['pd']));q=en(*de(z['qd']));loads+=p;b=bal[int(h),str(z['load_bus'])];b[0]+=p;b[1]+=q
 for z in rows(w.src/'terminal_coordinates.csv'):
  h=int(z['hour']);net=nw[str(h)];k=z['type'];i=z['id'];p=xexact[mp[int(z['p_index'])]];q=xexact[mp[int(z['q_index'])]]
  if k in ('branch','dcline'):bus=z['end_bus'];assert int(bus) in (net[k][i]['f_bus'],net[k][i]['t_bus']);sgn=1
  elif k=='added':
   assert assets[i]['carrier'] in re;bus=bid[assets[i]['bus']];sgn=-1;gen+=p;nre+=1
  elif k=='gen':
   obj=net[k][i];bus=str(obj['gen_bus']);sgn=-1
   if obj['carrier'] in re:gen+=p;nre+=1
  else:
   assert k in ('fixed_hydro','ne_storage','storage');bus=str(net['storage' if k=='fixed_hydro' else k][i]['storage_bus']);sgn=1
  b=bal[h,bus];b[0]+=sgn*p;b[1]+=sgn*q
 assert nre==29064 and len(bal)==6216
 margin=F(100*(10*gen-7*loads),10*(1<<K));kcl=[100*u(max(abs(b[i]) for b in bal.values())) for i in range(2)]
 mats=w.mats(x);ev=np.linalg.eigvalsh(mats)[:,0];g0=float(min(ev))
 checks=dict(original_native_rows=max(u(wc[0]),u(wl[0]))<=1e-6,original_native_bounds=u(vb)<=1e-6,strict_angle_rows=all(v>=0 for v in signed_angle),strict_quota=margin>=0,original_KCL=max(kcl)<=1e-4,original_G2=not g2 or u(min(g2))>=-1e-6,required_G0=(method!='G0' or g0>=-1e-6))
 out=dict(required_strength=method,G0_numerical_pass=g0>=-1e-6,scope='Original continuous KW08/2013, 168 hours, binary64 MPS and native primal replay using integer dyadic accumulation. G0 eigenvalue is numerical, strict quota and angle signs exact. Restricted search objective has no original-dual interpretation.',reviewer='/root/math_r',timestamp=datetime.now(timezone.utc).isoformat(),checks=checks,qualified=all(checks.values()),native_axis_count=len(mp),source_case_sha256=meta['case_sha256'],original_mps_sha256=H(orig),original_axis_sha256=H(w.src/'native_columns.csv'),source_metric_sha256=H(w.src/'audit_terms.csv'),native_primal_sha256=H(point),primary_primal_sha256=H(folder/'primal.csv') if (folder/'primal.csv').is_file() else None,program_sha256=H(__file__),reused_matrix_program_sha256=H(Path(__file__).parent/'g0_week.py'),energy_asset_hours=nre,demand_MWh=100*u(loads),wind_PV_MWh=100*u(gen),strict_margin_MWh=float(margin),exact_margin_MWh=str(margin),bus_hours=len(bal),KCL_P_MW=kcl[0],KCL_Q_MVAr=kcl[1],primal_upper_numerical_ceil_EUR=math.ceil(rebuilt) if all(checks.values()) else None,original_cost_EUR=float(rebuilt),native_scaled_cost_EUR=float(originalcost),native_rows=len(names)-1,original_linear_max=u(wl[0]),worst_linear_row=wl[1],original_quadratic_count=qcount,original_QC_max=u(wc[0]),worst_qc=wc[1],original_max_bound_violation=u(vb),strict_angle_count=len(angles),strict_angle_negative_count=sum(v<0 for v in signed_angle),worst_signed_angle=u(min(signed_angle)) if angles else None,G2_row_count=len(g2),G2_min=u(min(g2)) if g2 else None,G0_coordinate_order=37,G0_hours=168,G0_min=g0,G0_worst_hour=int(np.argmin(ev))+1,G0_hourly=ev.tolist())
 W(folder/'independent_original_dyadic.json',out);print({k:v for k,v in out.items() if k!='G0_hourly'},flush=True)
if __name__=='__main__':main()

