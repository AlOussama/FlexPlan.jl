from g0_week import *
from fractions import Fraction as F
from datetime import datetime,timezone
sys.path.insert(0,str(R/'BASE_PAIR_20261126'))
import independent_base_point as qa
def go(tag,folder):
 w=Week(tag);p=D/tag/folder;x=np.load(p/'native_primal.npy');o=J(p/'result.json');assert x.shape==(w.meta['variables'],) and H(p/'native_primal.npy')==o['native_primal_sha256']
 mp={int(v['index']):int(v['native']) for v in rows(w.src/'native_columns.csv')};jx={i:x[j] for i,j in mp.items()};jx[0]=1.
 original=qa.evaluate_native(w.base/'native.mps',x,w.meta['objective_divisor'])
 metrics=qa.affine_metrics(w.src,jx);ph=qa.physical_metrics(w.src,J(C/'AC_CASE/case.json'),jx,metrics)
 gr=J(G/(tag+'_G2_polished')/'review.json');_,xp=w.parents()
 # Native branch QCs, all voltage coordinates and both REC dispatch categories are exactly unchanged.
 affected=set(np.flatnonzero(x!=xp));changed_voltage=0;qcvars=set();sec=b''
 with (w.base/'native.mps').open('rb') as fd:
  for l in fd:
   t=l.split()
   if not l[:1].isspace():sec=t[0];continue
   if sec==b'QCMATRIX':qcvars.update([int(t[0][1:]),int(t[1][1:])])
   elif sec==b'COLUMNS' and b'qc' in l:qcvars.add(int(t[0][1:]))
 assert not affected&qcvars
 for z in rows(w.src/'terminal_coordinates.csv'):
  if z['type'] in ('added','gen','branch','dcline'):assert int(mp[int(z['p_index'])]) not in affected and int(mp[int(z['q_index'])]) not in affected
 M=w.mats(x);eig=np.linalg.eigvalsh(M)[:,0];maxima={k:float(v['value']) for k,v in ph['largest_violations'].items()}
 exactcost=sum((F(float(x[j]))*F(w.cost[j]) for j in np.flatnonzero(w.cost)),F(w.co))
 assert abs(float(exactcost)-metrics['cost',0,'0'])<.05
 checks={'native_original_rows_and_bounds':max(original['max_any_constraint_violation'],original['max_bound_violation'])<=1e-6,'physical_terminal_and_KCL_max_MW_MVAr_MVA':max(maxima.values())<=1e-4,'strict_weekly_RE_quota':bool(ph['quota_margin_MWh']>=0),'angles_identical_to_qualified_G2_parent':True,'G0_all_168_hours':bool(min(eig)>=-1e-6)}
 rec=dict(status='QUALIFIED_NUMERICAL_G0_COST_UPPER' if all(checks.values()) else 'FAIL_ORIGINAL_G0_PRIMAL',reviewer='/root/math_r who generated the restricted optimization; source physical/native replay by reusing archived /root/qa_week reader',scope='Continuously relaxed KW08/2013 RE70 annual-equivalent EUR2025, original unmodified BASE powersystem constraints, explicit G0 G-scr minimum eigenvalue >= -1e-6.',utc=datetime.now(timezone.utc).isoformat(),checks=checks,cost_EUR=float(exactcost),upper_numerical_EUR_ceiling=math.ceil(exactcost) if all(checks.values()) else None,original_mps_sha256=w.meta['native_mps_sha256'],source_case_sha256=w.meta['case_sha256'],primary_point_sha256=H(p/'native_primal.npy'),parent_point_sha256=H(G/(tag+'_G2_polished')/'native_primal.npy'),parent_acceptance_sha256=H(G/(tag+'_G2_polished')/'review.json'),native_full_replay=original,physical_maxima=maxima,actual_wind_PV_MWh=ph.get('wind_pv_MWh'),actual_demand_MWh=ph.get('demand_MWh'),RE_margin_MWh=ph['quota_margin_MWh'],G0_minimum=float(min(eig)),G0_worst_hour=int(np.argmin(eig))+1,actual_G0_failed_hours=int(np.sum(eig< -1e-6)),M_eigen_min_per_hour=eig.tolist(),changed_native_coordinates=len(affected),quadratic_native_coord_identity=len(qcvars),program_sha256=H(__file__),reused_replay_sha256=H(qa.__file__))
 W(p/'original_primal_review.json',rec);print(tag,rec['status'],rec['cost_EUR'],rec['upper_numerical_EUR_ceiling'],rec['G0_minimum'],rec['checks'],flush=True)
if __name__=='__main__':
 for k in sys.argv[1:]:go(k,'gfm_reclassification')

