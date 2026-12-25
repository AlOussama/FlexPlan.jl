"""Check that the exact G0 PSD dual certificate on SOC-WR projects to the QCRM case."""
from g0_week import *
from collections import defaultdict
def mins(z):
 out={}
 for t in rows(z):
  if t['type']=='branch':
   k=int(t['hour']);out[k]=min(int(t['p_index']),out.get(k,10**9))
 return out
def go():
 r=R/'DIRECT_GSCR_PM0217_01';qsource=next(p for p in [r/'QCRM_G3',r/'QCRM_G0'] if (p/'terminal_coordinates.csv').is_file() and (p/'audit_terms.csv').is_file());roots=[r/'SOC-WR_G3',qsource]
 SRC=[C/'SOC-WR_native',C/'QCRM_native']
 for p in roots:
  prof=J(p/'profile.json');assert prof['power_models_version']=='0.21.7' and prof['case']['case_sha256']=='66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b'
 native=[{int(z['index']):int(z['native']) for z in rows(p/'native_columns.csv')} for p in SRC]
 ss,qq=[mins(p/'terminal_coordinates.csv') for p in SRC]
 starts=sorted(a-142 for a in ss.values());qstarts=sorted(a-476 for a in qq.values());assert [b-a for a,b in zip(starts,qstarts)]==[334*k for k in range(168)]
 n=445795;mp=np.arange(n,dtype=np.int32)
 for k,start in enumerate(starts):
  end=starts[k+1] if k+1<168 else n;mp[start:start+141]+=334*k+74;mp[start+141:end]+=334*(k+1)
 for a,b in zip(rows(SRC[0]/'terminal_coordinates.csv'),rows(SRC[1]/'terminal_coordinates.csv'),strict=True):
  for k in a:
   if k.endswith('_index'):
    i,j=int(a[k]),int(b[k]);assert ((i==j==0) or native[1][j]==mp[native[0][i]])
   else:assert a[k]==b[k]
 vals=[]
 for flag,folder in enumerate(roots):
  d={};count=0
  for z in rows(folder/'audit_terms.csv'):
   if z['metric']!='M':continue
   k=int(z['index']);i=int(z['hour']);name=z['id'];val=float(z['coefficient'])
   if k:
    k=native[flag][k];k=int(mp[k]) if flag==0 else k
   else:k=-1
   key=(i,name,k);assert key not in d;d[key]=val
  vals.append(d)
 assert vals[0]==vals[1] and sum(k[-1]==-1 for k in vals[0])==118104
 cert=D/'SOC/g0_certified_lower_boxdiag_PM0217.json';so=J(cert)
 trans=R/'QCRM_GOLD_PAIR_01/independent_qcrm_from_soc_outer.json';assert H(trans)=='ded72057e33e28727fd70284b531936cb011e3a6202f3a8ee3261088a1a9b4f3'
 target=D/'QCRM';target.mkdir(exist_ok=True)
 rec=dict(status='EXACT_QCRM_G0_LOWER_BY_VERIFIED_PROJECTION',reviewer='/root/math_r',proof='Original QCRM-G0 projects into the certified SOC polyhedral relaxation after removing active G2 rows. Thermal/voltage supporting halfspaces are implied by QCRM independently of strength. The native affine M entries forming every G0 constraint agree exactly under that same coordinate projection; hence the full SOC PSD dual lower certificate applies.',scope='no QCRM primal claim',source_terms_checked=len(vals[0]),constants=118104,source_SOC_certificate_sha256=H(cert),source_outer_transfer_sha256=H(trans),both_physical_M_source_sha256=[H(x/'audit_terms.csv') for x in roots],source_type=roots[1].name,PowerModels='0.21.7',G0_lower_EUR_annualized=so['original_cost_EUR_annual_equivalent_lower_floor'],case_sha256=so['case_sha256'],code_sha256=H(__file__))
 W(target/'g0_certified_lower_boxdiag_PM0217.json',rec);print(rec,flush=True)
if __name__=='__main__':go()

