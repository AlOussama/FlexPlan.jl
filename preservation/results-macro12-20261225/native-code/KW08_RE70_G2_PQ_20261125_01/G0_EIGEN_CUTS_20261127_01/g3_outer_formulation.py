"""Independent check of a G3 QCP outer LP, including QCRM tangents and source cones."""
from g0_week import *
from fractions import Fraction as F
from collections import Counter
import importlib.util
def loadreview(p):
 s=importlib.util.spec_from_file_location(p.stem,p);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
def main(src,out):
 old=loadreview(G/'independent_outer_math.py');p=old.parse(src/'native.mps');t=old.parse(out/'native.mps')
 meta=J(src/'profile.json');assert meta['case']['case_sha256']==J(out/'export.json')['case_sha256'] and meta['strength_method']=='G3'
 assert (p['common'],p['obj'],p['sense'])==(t['common'],t['obj'],t['sense']) and H(src/'native_columns.csv')==H(out/'native_columns.csv')
 assert set(p['q'])==set(t['sense']) and not t['q'];assert len(p['q'])==8736+(41160 if meta['formulation']=='QCRM' else 26208)
 count=Counter()
 for name,qq in p['q'].items():
  q={ij:F(float(a)) for ij,a in qq.items()};aa={j:F(float(a)) for j,a in p['a'][name].items()};bb={j:F(float(a)) for j,a in t['a'][name].items()}
  assert all(bb[j]==v for j,v in aa.items());df={j:v for j,v in bb.items() if j not in aa};dg={i:a for (i,j),a in q.items() if i==j}
  a=F(float(p['rhs'].get(name,0)));b=F(float(t['rhs'].get(name,0)));sense=p['sense'][name]
  def positive(j):return p['lb'].get(j,b'0') is not None and F(float(p['lb'].get(j,b'0')))>=0
  if sense==b'G' and len(q)>1:
   h,=[i for i,z in dg.items() if z==1];tails={i for i,z in dg.items() if z==-1};assert positive(h) and len(q)==len(tails)+1==len(dg) and not aa and a==b==0
   assert set(df)<={h}|tails and df.get(h)==1 and sum(df.get(i,0)**2 for i in tails)<=1;fam='head_nonnegative_SOC'
  elif len(q)==1:
   j,k=next(iter(dg.items()));assert len(q)==len(dg) and (k>0 and sense==b'L' or k<0 and sense==b'G') and set(df)<={j} and j not in aa
   z=a+df.get(j,0)**2/(4*k);assert b>=z if k>0 else b<=z;fam='single_quadratic_support'
  elif len(q)==2:
   assert len(dg)==2 and set(dg.values())=={1} and set(df)<=set(dg) and not aa and sense==b'L' and a>=0 and b>=0 and b*b>=a*sum(z*z for z in df.values());fam='branch_MVA_disc'
  elif meta['formulation']=='QCRM':
   cross=[(j,k) for j,k in q if j!=k];assert len(q)==4 and len(dg)==2 and set(dg.values())=={1} and len(cross)==2 and cross[1]==cross[0][::-1] and all(q[k]==F(-1,2) for k in cross)
   u,v=cross[0];assert positive(u) and positive(v) and not aa and set(df)<=set(dg)|{u,v} and a==b==0 and sense==b'L'
   wz=df.get(u,0)+1;assert df.get(v,0)==-wz-1 and sum((df.get(j,0)/2)**2 for j in dg)+wz*wz<=1;fam='QCRM_branch_current_cone'
  else:
   j,k=dg;coef=dg[j];assert sense==b'L' and len(aa)==1 and set(aa.values())=={1} and coef==dg[k]>0 and q[j,k]==q[k,j]==-coef and set(df)<={j,k}
   sl=df.get(j,0);assert df.get(k,0)==-sl and b>=a+sl*sl/(4*coef);fam='LPAC_cosine_quadratic_support'
  count[fam]+=1
 assert p['file_sha']==J(src/'export.json')['native_mps_sha256']==J(out/'profile.json')['parent_mps_sha256'] and t['file_sha']==J(out/'export.json')['native_mps_sha256']
 rec=dict(status='CERTIFIED_NATIVE_G3_OUTER',original_native_binary64_outer=True,original_sha256=p['file_sha'],outer_sha256=t['file_sha'],native_rows=len(p['q']),families=dict(count),all_ordinary_data_sha256=p['common'],objective_sha256=p['obj'],native_axis_sha256=H(src/'native_columns.csv'),case_sha256=meta['case']['case_sha256'],code_sha256=H(__file__),reader_sha256=H(G/'independent_outer_math.py'))
 W(out/'independent_outer_formulation_math.json',rec);print(rec,flush=True)
if __name__=='__main__':main(Path(sys.argv[1]),Path(sys.argv[2]))

