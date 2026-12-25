"""Freeze all concluded independent BASE reviews for the two 168-hour AC formulations."""
from pathlib import Path
import datetime,hashlib,json,re
B=Path(__file__).resolve().parent
def read(p):return json.loads(p.read_bytes())
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
old_path=B.parent/'CONFIRMED_QBOX/independent_final_week_review.json'
old=read(old_path)
gp=B.parent.parent/'PAPER_A_BUNDLE_20261123_GOLD01/02_final_rows/WK08-70-G2-LP.json'
gold=read(gp)['maxima']
tol={k:gold[k]['dimensioned_threshold'] for k in ['weekly_quota_MWh','original_KCL_MW','G2_row_pu']}
kpis={};attempts={};models={}
for form in ['LPAC','SOC-WR']:
    m=B/form/'independent_base_model_review.json'
    models[form]=dict(evidence=sha(m),original_base_mps_sha256=read(m)['base_mps_sha256'],physical_reference_G2=old['physical_comparison_representatives'][form])
for d in sorted(p for p in B.iterdir() if p.is_dir() and p.name.startswith(('LPAC','SOC-WR'))):
    if d.name=='SOC-WR_conic_certificate_replay':
        continue
    out=read(d/'outcome.json')
    rv={p.name:sha(p) for p in sorted(d.glob('independent*.json'))}
    log=next(p for p in (d/'native_solver.log',d/'mosek.log') if p.exists())
    at=dict(formulation=out['formulation'],termination=out['termination'],result_count=out['result_count'],objective_kind=out.get('objective_kind','annualized_cost'),restricted=out.get('restricted_witness_search'),outcome_sha256=sha(d/'outcome.json'),solver_log_sha256=sha(log),independent_receipts_sha256=rv)
    assert out['case_sha256']==old['study_case_sha256']
    if out['result_count']:
        rep=read(d/'independent_base_point_review.json')
        ph=rep['physical_replay']; vals={k:v['value'] for k,v in ph['largest_violations'].items()}
        assert rep['evidence_sha256']['outcome']==at['outcome_sha256'] and rep['evidence_sha256']['native_log']==at['solver_log_sha256']
        if out.get('restricted_witness_search'):assert 'independent_fixed_voltage_review.json' in rv
        delta=old['AC_points'][models[out['formulation']]['physical_reference_G2']]['cost']-rep['annualized_EUR2025_source_terms']
        cost=at['objective_kind']=='annualized_cost'
        kpis[d.name]=dict(objective_role='restricted_cost_point' if cost and at['restricted'] else ('cost_point' if cost else 'zero_objective_witness_only'),annualized_EUR2025=rep['annualized_EUR2025_source_terms'],renewable_percent=ph['wind_pv_percent'],weekly_RE_margin_MWh=ph['quota_margin_MWh'],strict_quota=ph['strict_quota_met'],GOLD_quota_diagnostic=ph['quota_margin_MWh']>=-tol['weekly_quota_MWh'],GOLD_active_KCL_diagnostic=vals['P_KCL_MW']<=tol['original_KCL_MW'],physical_max_violations=vals,original_MPS=rep['original_MPS'],disabled_G2=rep['post_hoc_G2'])
        if cost:
            kpis[d.name].update(G2_representative_minus_this_point_EUR_per_year=delta,relative_difference_percent_of_this_BASE_point=100*delta/rep['annualized_EUR2025_source_terms'],comparison_role='arithmetic candidate-point differences only; no optimal G2 cost premium established')
    elif d.name=='SOC-WR_mosek':
        assert '1294' in out['solver_message'] and 'MOSEK error 1294' in log.read_text(errors='replace')
    elif d.name=='LPAC_mosek':
        stop=d/'stop_receipt.json'; st=read(stop)
        assert sha(stop)==out['stop_receipt_sha256'].lower() and sha(log)==st['log_sha256'].lower() and st['status']==out['termination']=='STOPPED_BY_ORCH'
        at['administrative_stop_receipt_sha256']=sha(stop)
    else:assert 'independent_termination_replay.json' in rv
    attempts[d.name]=at
solar=(B/'SOC-WR_mosek_conic/independent_contradictory_certificate_review.json')
assert solar.exists()
report=dict(scope='Continuous BASE cases, KW08/2013, 168 hours, 70 percent minimum realized weekly wind and PV; LPAC / SOC-WR',reviewer='/root/qa_week',role='Independent read-only model and result verification; no solver launched by reviewer',case_sha256=old['study_case_sha256'],models=models,case_source='CONFIRMED_QBOX/AC_CASE/case.json',G2_comparison_receipt_sha256=sha(old_path),GOLD_diagnostic_thresholds=tol,GOLD_diagnostic_source_sha256=sha(gp),points=kpis,attempts=attempts,interpretation=dict(primal_points='Both BASE models have independently replayed numerical primal witnesses. No exact arithmetic certificate of primal feasibility or cost optimality asserted.',SOC_WR_MOSEK='MOSEK reported prim_infeas_cer; independent Gurobi witness tested in that same serialized task. See conflicting report.',SOC_WR_conflict_receipt_sha256=sha(solar),SOC_WR_dual_ray_review_sha256=sha(B/'SOC-WR_conic_certificate_replay/independent_farkas_ray_review.json'),disabled_G2='All discarded strength inequalities evaluated on each primal point. Deficits do not violate BASE.',cost='A feasible point from a restricted cost run estimates an upper bound for the unrestricted minimum subject to numerical residuals. A zero-objective point yields only an evaluated cost. Historical DC tolerances for weekly quota and active KCL indexed above do not define a Q or MVA tolerance.'),reviewer_code_sha256=sha(Path(__file__)),created_UTC=datetime.datetime.now(datetime.timezone.utc).isoformat())
dest=B/'independent_base_pair_final.json'
with dest.open('x') as f:json.dump(report,f,indent=2,allow_nan=False)
print(sha(dest),len(attempts),len(kpis))

