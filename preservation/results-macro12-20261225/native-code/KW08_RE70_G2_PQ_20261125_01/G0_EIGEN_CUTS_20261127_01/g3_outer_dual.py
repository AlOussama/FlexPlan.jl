from g0_week import *
from g3_outer_formulation import loadreview
from fractions import Fraction as F
def go(tag,out,run):
 name={'LPAC':'LPAC','SOC':'SOC-WR','QCRM':'QCRM'}[tag];canonical=R/'DIRECT_GSCR_PM0217_01'/(name+'_G3');chosen=canonical if tag=='LPAC' else canonical.parent/(name+'_G3_outer_source');d=D/tag
 projection=J(d/'physical_G0_to_native_G3_network.json');strength=J(d/'physical_G0_to_native_G3_strength.json');assert projection['status']=='EXACT_ORIGINAL_NETWORK_G0_TO_G3' and H(canonical/'native.mps')==projection['G3_sha256']==strength['native_G3_sha256']
 old=loadreview(G/'independent_outer_dual.py');form=J(out/'independent_outer_formulation_math.json');assert form['original_sha256']==H(chosen/'native.mps')
 if chosen!=canonical:
  scaling=loadreview(G/'independent_outer_math.py').verify_scaling(chosen,canonical)
 else:scaling={'kind':'identity','original_sha256':H(canonical/'native.mps')}
 # When the two rotation definitions are individually unbounded, bound their
 # joint solution from 0<=q_i<=max_x M_ii. This controls all 26,208 native
 # bridge columns without attributing any extra restriction to the outer model.
 oldinfer=old.infer;cert_details={}
 def original_domains(A,b,se,lo,hi):
  hist=oldinfer(A,b,se,lo,hi);axes=np.load(d/'native_G3_only_rows_cols.npz');drop=axes['dropped'];n=len(lo);q=drop[drop<n-26208]
  assert len(q)==17472
  mv=F(0)
  amap={int(z['index']):int(z['native']) for z in rows(canonical/'native_columns.csv')}
  diag={}
  for z in rows(canonical/'audit_terms.csv'):
   if z['metric']!='M':continue
   i,j=z['id'].split('_');k=int(z['index'])
   if i!=j:
    assert not k;mv=max(mv,abs(F(float(z['coefficient']))));continue
   h=(z['hour'],i);a=F(float(z['coefficient']));v=1 if k==0 else (hi[amap[k]] if a>0 else lo[amap[k]])
   assert np.isfinite(v);diag[h]=diag.get(h,F(0))+a*F(float(v))
  assert len(diag)==6216;ub=math.ceil(max(diag.values()));bound=math.ceil(max(2*ub,mv));assert ub>0 and bound<2**53
  hi[q]=np.minimum(hi[q],ub);lo[q]=np.maximum(lo[q],0);hi[n-26208:]=np.minimum(hi[n-26208:],bound);lo[n-26208:]=np.maximum(lo[n-26208:],-bound);assert np.all(lo<=hi)
  cert_details.update(derived_maximum_node_diagonal=ub,exact_uniform_bridge_absolute_bound=bound,node_rows=len(diag),q_upper_count=len(q),rotation_rows=26208)
  return hist
 old.infer=original_domains
 def persist(folder,rec):
  rec.update(source_case_sha256=J(canonical/'export.json')['case_sha256'],full_original_projection_sha256=H(d/'physical_G0_to_native_G3_network.json'),strength_extension_sha256=H(d/'physical_G0_to_native_G3_strength.json'),scaled_source_identity=scaling,derived_support=cert_details,additional_review_code_sha256=H(__file__),scope='Exact lower bound for original native network, canonically defined original G0 PSD constraint, and native G3; stored affine dual solve can be stopped provided the finite dyadic recalculation supplies a lower bound. Domains for residual support apply to every original physical G0-feasible extension.')
  W(folder/'independent_G0_G3_outer_cost_bound.json',rec);print(tag,rec.get('class',rec.get('classification')),rec.get('exact_bound_EUR_floor'),cert_details,flush=True)
 old.store=persist;old.r=out.parent;old.main(out.name,False,str(run))
if __name__=='__main__':go(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]))

