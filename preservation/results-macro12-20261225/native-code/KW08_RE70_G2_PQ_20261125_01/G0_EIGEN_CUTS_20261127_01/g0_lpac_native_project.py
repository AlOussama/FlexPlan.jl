from g0_week import *
from fractions import Fraction as F
def project():
 tag='LPAC';w=Week(tag);d=D/tag;src=R/'DIRECT_GSCR_PM0217_01/LPAC_G3_solve';s=J(src/'outcome.json');xp=np.load(src/'native_primal.npy');assert H(src/'native_primal.npy')==s['native_primal_sha256']
 axes=d/'native_G3_only_rows_cols.npz';assert H(axes)==J(d/'physical_G0_to_native_G3_strength.json')['deletion_axes_sha256'];ids=np.load(axes)['dropped'];keep=np.ones(len(xp),bool);keep[ids]=False;xx=xp[keep];assert len(xx)==w.meta['variables']
 _,g2=w.parents();case=J(C/'AC_CASE/case.json');mp={int(v['index']):int(v['native']) for v in rows(w.src/'native_columns.csv')};gids=[]
 demand=sum(F(q['pd']) for net in case['nw'].values() for q in net['load'].values())*100
 for z in rows(w.src/'terminal_coordinates.csv'):
  if z['type']=='added' or z['type']=='gen' and case['nw'][z['hour']]['gen'][z['id']]['carrier'] in ('solar','onwind','offwind-ac','offwind-dc'):gids.append(mp[int(z['p_index'])])
 ma=lambda x:float(sum((F(x[j]) for j in gids),F(0))*100-F(7,10)*demand)
 a,b=ma(xx),ma(g2);M=w.mats(xx);mg=w.mats(g2);lo=0;hi=1
 if np.linalg.eigvalsh(M)[:,0].min()>=-1e-7:hi=0
 else:
  for _ in range(40):
   md=(lo+hi)/2
   if np.linalg.eigvalsh((1-md)*M+md*mg)[:,0].min()>=-1e-7:hi=md
   else:lo=md
 t=max(0.,hi+1e-7,(.01-a)/(b-a) if a<.01 and b>a else 0.)
 t=min(t,1.);x=(1-t)*xx+t*g2;out=d/'native_G3_projected';out.mkdir(exist_ok=False)
 with (out/'native_primal.npy').open('xb') as f:np.save(f,x)
 rec=dict(source_G3_sha256=s['mps_sha256'],source_native_primal_sha256=s['native_primal_sha256'],deletion_axes_sha256=H(axes),original_BASE_sha256=w.meta['native_mps_sha256'],source_cost_EUR=w.stats(xx)['original_cost_EUR'],source_min_eigenvalue=float(np.linalg.eigvalsh(M)[:,0].min()),source_quota_margin_MWh=a,guide_quota_margin_MWh=b,guide_fraction=t,output_quota_margin_MWh=ma(x),output_native_sha256=H(out/'native_primal.npy'),output_cost_EUR=w.stats(x)['original_cost_EUR'],program_sha256=H(__file__))
 W(out/'projected_reference.json',rec);print(rec,flush=True)
if __name__=='__main__':project()

