from g0_week import *
from fractions import Fraction as F
from collections import defaultdict
from datetime import datetime,timezone
def go(label):
 w=Week(label);src=R/'DIRECT_GSCR_PM0217_01'/({'LPAC':'LPAC','SOC':'SOC-WR','QCRM':'QCRM'}[label]+'_G3')
 d=D/label; dat=np.load(d/'g0_dual_base_domain_data.npz');A=J(d/'g0_dual_stage_a.json')
 assert H(d/'g0_dual_base_domain_data.npz')==A['domain_support_sha256']
 P=src/'audit_terms.csv';T=src/'terminal_coordinates.csv';prof=J(src/'profile.json');assert prof['power_models_version']=='0.21.7' and prof['case']['case_sha256']==w.meta['case_sha256']
 # All device online and added-investment coordinates are allocated before the formulation-dependent certificates.
 tkeys=['type','hour','id','end_bus','p_index','online_index','q_factor_pu','rating_pu']
 for z,k in zip(rows(w.src/'terminal_coordinates.csv'),rows(T),strict=True):assert all(z[y]==k[y] for y in tkeys) and (z['type']=='added' or z['q_index']==k['q_index'])
 ids={int(z['index']):int(z['native']) for z in rows(w.src/'native_columns.csv')}
 mc=np.zeros((168,37,37));ba=defaultdict(dict);seen=set();devs=set()
 for z in rows(P):
  if z['metric']!='M':continue
  h=int(z['hour'])-1;i,j=[int(a)-1 for a in z['id'].split('_')];k=int(z['index']); val=float(z['coefficient'])
  assert i<=j
  if not k:
   assert (h,i,j) not in seen;seen.add((h,i,j));mc[h,i,j]=mc[h,j,i]=val
  elif val:
   assert i==j and k in ids;col=ids[k];assert col not in ba[h,i];ba[h,i][col]=val;devs.add(col)
 assert len(seen)==168*37*38//2
 # Every nonzero decision coefficient in each actual diagonal corresponds to the same native decision
 # found in the original signed G2 node expression (including SYN/PHS credit and renewable projects).
 y=dat['y'];r=[F(z) for z in w.r];box={int(k):F(v) for k,v in zip(dat['cols'],dat['xabs'])}
 assert devs==set(box) and np.isfinite(y).all() and y.min()>=0
 off=w.off;exact_loss=F(0);gamma=F(0);mx=0.;mcerr=F(0);ct=0
 smin=np.inf;snaps=[]
 def sqrtlo(u):
  return F(math.isqrt((u.numerator<<144)//u.denominator),1<<72)
 exact_cap_penalty=F(0);active=0;maxdelta=0.
 for h in range(168):
  l=[F(v) for v in y[h]];v=[sqrtlo(u*m) for u,m in zip(l,r)]
  # For every PSD feasible M, 0 <= M_ii <= U_i; optimize the rank-one
  # test vector using those G2-free upper bounds, then certify its exact dyads.
  U=[max(F(0),F(mc[h,i,i])+sum((abs(F(a))*box[k] for k,a in ba[h,i].items()),F(0))) for i in range(37)]
  start=np.sqrt(y[h]*np.asarray(w.r));vh=start.copy();uf=np.asarray([float(q) for q in U]);kk=-mc[h].copy();np.fill_diagonal(kk,0)
  assert np.min(uf)>0
  for it in range(500):
   # Coordinate maximizer above the lower anchors for sum(2*kij*vi*vj-U_i*vi^2).
   old=vh.copy()
   for i in range(37):vh[i]=max(start[i],float(kk[i]@vh)/uf[i])
   if np.max(abs(vh-old))<1e-13:break
  v=[F(float(q)) for q in vh];active+=int(np.sum(vh>start+1e-10));maxdelta=max(maxdelta,float(np.max(vh-start)))
  for i in range(37):
   exact_cap_penalty+=max(F(0),v[i]**2-l[i]*r[i])*U[i]
   jj=h*37+i;s,e=w.A.indptr[jj:jj+2]
   src0={int(k):F(q) for k,q in zip(w.A.indices[s:e],w.A.data[s:e]) if q};di=ba[h,i];assert set(src0)==set(di)
   offset=abs(F(w.const[jj])-sum((F(mc[h,i,j])*r[j] for j in range(37)),F(0)))
   err=offset
   for k,q in src0.items():err+=abs(q-F(di[k])*r[i])*box[k];ct+=1
   gamma+=l[i]*err;mcerr=max(mcerr,err)
   for j in range(i+1,37):
    e=F(mc[h,i,j]);assert e<=0;mx=max(mx,abs(float(e)-off[i,j]));excess=l[i]*r[j]+l[j]*r[i]-2*v[i]*v[j]
    exact_loss-=e*excess
 assert mx<1e-9
 z=F(int(A['source_native_rational_z_num']),int(A['source_native_rational_z_den']))
 lower=(z-exact_loss-exact_cap_penalty-gamma)*1048576
 rec=dict(reviewer='/root/math_r',status='EXACT_COST_LOWER_ORIGINAL_NATIVE_G0',case_sha256=w.meta['case_sha256'],original_base_mps_sha256=w.meta['native_mps_sha256'],stage_a_sha256=H(d/'g0_dual_stage_a.json'),actual_upper_triangle_source_sha256=H(P),G3_terminal_sha256=H(T),original_G2_ledger_sha256=H(w.src/'audit_terms.csv'),review_code_sha256=H(__file__),usual_source_terms_checked=ct,all_actual_triangle_constants=len(seen),max_physical_offdiag_difference=mx,worst_native_G2_minus_Mr_box_abs_bound=float(mcerr),dual_weighted_affine_roundoff_correction_EUR=float(gamma*1048576),dual_weighted_PSD_lift_correction_EUR=float(exact_loss*1048576),original_cost_EUR_annual_equivalent_lower_floor=math.floor(lower),exact_numerator=str(lower.numerator),exact_denominator=str(lower.denominator),proof='For nonnegative original node multipliers y and fixed positive r, pick dyadic v_i=floor(2^72 sqrt(y_i r_i))/2^72. Positive semidefiniteness implies v^T M v>=0 and Mii>=0, so y^T M r >= sum_{i<j} Mij(y_i r_j+y_j r_i-2 v_i v_j). Use the actual G3-exported finite M coefficients; bound deviations of the signed native G2 rows from M r on domains propagated without G2. The original linked outer LP dual is projected to valid row signs. Its affine stationarity residuals are minimized on the same G2-free boxes. All operations affecting the reported floor use exact rationals.')
 rec.update(upper_diagonal_penalty_EUR=float(exact_cap_penalty*1048576),adjusted_nodes=active,max_adjustment=maxdelta,proof='For each h and every dyadic v, PSD implies v^T M v >= 0. Use base-domain diagonal caps U_i=M0_ii+sum |a_ik| maxabs(x_k) and PSD diagonal lower zero. Thus y^T Mr >= sum Mij (yi*rj+yj*ri-2vi*vj) - sum U_i max(vi^2-yi*ri,0). Correct for finite physical coefficient differences as in the original PM0.21.7 certificate. Search the v coordinates numerically, convert each to its exact dyad; all arithmetic relevant to the final lower floor is exact.',PowerModels=prof['power_models_version'],model_profile_sha256=H(src/'profile.json'));W(d/'g0_certified_lower_boxdiag_PM0217.json',rec);print(label,rec['original_cost_EUR_annual_equivalent_lower_floor'],rec['dual_weighted_PSD_lift_correction_EUR'],rec['dual_weighted_affine_roundoff_correction_EUR'],flush=True)
if __name__=='__main__':
 for label in sys.argv[1:]:go(label)

