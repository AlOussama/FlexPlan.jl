"""Bind four independent outer-formulation and dual receipts to their original QCPs."""
from pathlib import Path
from fractions import Fraction
import hashlib,json
root=Path(__file__).resolve().parent
def sha(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def read(path):return json.loads(path.read_bytes())
results={}
for key in ['LPAC_BASE','LPAC_G2','SOC_BASE','SOC_G2']:
    outer=root/(key+'_outer')
    run=root/(key+'_outer_dual') if key=='LPAC_BASE' else outer
    structure=outer/'independent_outer_formulation_math.json'
    proof=run/'independent_outer_cost_bound.json'
    f=read(structure);d=read(proof)
    assert f['original_native_binary64_outer'] and not f['checks']['binary64']['failed']
    assert d['outer_review_sha256']==sha(structure)
    assert d['outer_sha256']==f['outer_sha256']==sha(outer/'native.mps')
    assert d['dual_sha256']==sha(run/'lp_duals.npz')
    assert d['outcome_sha256']==sha(run/'outcome.json')
    assert d['classification']=='EXACT_LAGRANGE_LOWER_FOR_ORIGINAL_BINARY64_QCP'
    assert not d['unbounded_support_count']
    bound=Fraction(int(d['exact_bound_numerator']),int(d['exact_bound_denominator']))
    assert d['exact_bound_EUR_floor']==bound.numerator//bound.denominator
    results[key]={'original_QCP_SHA256':f['original_sha256'],'outer_MPS_SHA256':d['outer_sha256'],'structural_review':str(structure.relative_to(root)),'structural_review_SHA256':sha(structure),'cost_bound_review':str(proof.relative_to(root)),'cost_bound_review_SHA256':sha(proof),'dual_sha256':d['dual_sha256'],'backend_termination':d['status'],'sign_projection_count':d['clamped_wrong_sign_multipliers'],'nonzero_exact_stationarity_count':d['nonzero_exact_stationarity_residuals'],'unbounded_residual_support':0,'exact_EUR_2025_annual_equivalent_lower_floor':d['exact_bound_EUR_floor'],'original_objective_divisor':d['objective_divisor'],'fractional_LB_retained_in_cost_receipt':True,'native_row_domains_checked':f['checks']['binary64']['counts'],'literal_decimal_relaxation_test_failures':f['checks']['decimal_tokens']['failed']}
ctrl=root/'LPAC_BASE_outer'/'independent_outer_simplex_stop.json'
summary={'reviewer':'/root/math_r','scope':'KW08/2013, original 168-hour RE70 LPAC and SOC-WR continuous BASE and G2 planning QCPs with original native binary64 coefficients. Certificates are lower bounds on their minima in original EUR2025 annual-equivalent units. They do not qualify an incumbent or an AC operating point.','method':'For the actual exported supporting halfspaces, check the SOC sign/domain and Cauchy bounds or complete the square in the LPAC cosine row; preserve all original non-QC entries and objective. With signs projected on native Pi, calculate b*Pi and exact c−A.T*Pi in dyadic arithmetic, then minimize each residual over mathematically inferred outer-variable bounds. Signed finite endpoints are rounded outward; reported currency is rounded down.','decimal_boundary':'On LPAC BASE, 644 printed-decimal tangent comparisons can undershoot the literal decimal source inequality by roundoff. The independently certified original is the actual native binary64 MPS. The other three immediate parent-to-outer row tests additionally passed for decimal tokens. Exact positive dyadic SOC line rescaling is verified in native coordinates.','cases':results,'superseded_simplex_stoppage_sha256':sha(ctrl),'review_code':{p.name:sha(p) for p in [root/'independent_outer_math.py',root/'independent_outer_dual.py',Path(__file__)]}}
out=root/'independent_outer_final.json';out.write_text(json.dumps(summary,indent=2)+'\n',encoding='utf8')
print(sha(out),[(k,v['exact_EUR_2025_annual_equivalent_lower_floor']) for k,v in results.items()])

