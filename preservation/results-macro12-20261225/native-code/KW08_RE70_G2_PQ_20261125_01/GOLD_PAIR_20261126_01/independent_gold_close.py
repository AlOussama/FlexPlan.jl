"""Freeze four cost and four capped feasibility reviews once each terminal receipt is available."""
from pathlib import Path
from fractions import Fraction
import json,datetime
from independent_gold import G,F,B,qa,sha,read,write
def run():
    cases={};bounds={};diff={}
    for name in ['SOC_G2','SOC_BASE','LPAC_BASE','LPAC_G2']:
        costdir=G/name;budgetdir=G/(name+'_cap')
        r=read(costdir/'independent_outcome_review.json'); cr=read(budgetdir/'independent_outcome_review.json');m=read(costdir/'independent_model.json')
        assert m['case_sha256']==sha(F/'AC_CASE/case.json') and r['model_review_sha256']==sha(costdir/'independent_model.json')
        assert r['outcome_sha256']==sha(costdir/'outcome.json') and cr['outcome_sha256']==sha(budgetdir/'outcome.json')
        c=read(costdir/'independent_pairrow_cost_bound.json')
        assert c['original_MPS_sha256']==m['historical_mps_sha256'] and c['bound']['finite'] and c['bound']['n_unbounded_cost_coordinates']==0
        L=Fraction(int(c['bound']['numerator']),int(c['bound']['denominator']))
        assert L>0
        metric=None
        if r['result_count']:
            p=r['physical_replay'];viol={k:v['value'] for k,v in p['largest_violations'].items()}
            metric=dict(annualized_EUR2025=r['original_cost_EUR2025'],realized_wind_PV_percent=p['wind_pv_percent'],weekly_quota_margin_MWh=p['quota_margin_MWh'],G2_min_pu=r['min_G2_margin_pu'],G2_deficits_below_historical_threshold=r['rows_failing_GOLD_G2'],dimensioned_metrics=viol,GOLD_active_KCL_pass=r['GOLD_KCL_pass'],GOLD_quota_pass=r['GOLD_quota_pass'],strict_quota=p['strict_quota_met'],enforced_G2_diagnostic_pass=r['GOLD_G2_pass'],original_matrix=r['original_MPS'])
        cases[name]=dict(historical_MPS_sha256=m['historical_mps_sha256'],solved_MPS_sha256=m['solved_mps_sha256'],model_review_sha256=sha(costdir/'independent_model.json'),solver_status=r['termination'],solver_primal_count=r['result_count'],point=metric,reported_numerical_attributes=r['numerical_Gurobi_attributes'],budget_search=dict(status=cr['termination'],cost_cap_EUR2025=cr['cost_cap_EUR2025'],primal_count=cr['result_count'],voltage_fixed=bool(cr['restricted_search']),implies_global_cost_lower_bound=False),cost_review_sha256=sha(costdir/'independent_outcome_review.json'),cap_review_sha256=sha(budgetdir/'independent_outcome_review.json'),analytical_objective_lower=dict(value_EUR2025=float(L),numerator=str(L.numerator),denominator=str(L.denominator),audit_sha256=sha(costdir/'independent_pairrow_cost_bound.json')))
    for d in G.glob('*_budget_witness'):
        name=d.name.removesuffix('_budget_witness');r=read(d/'independent_outcome_review.json')
        c=dict(termination=r['termination'],primal_count=r['result_count'],cost_cap_EUR2025=r['cost_cap_EUR2025'],point_cost_EUR2025=r.get('original_cost_EUR2025'),physical=r.get('physical_replay'),G2_min_pu=r.get('min_G2_margin_pu'),audit_sha256=sha(d/'independent_outcome_review.json'))
        if r['result_count']:
            c.update(GOLD_P_KCL=r['GOLD_KCL_pass'],GOLD_quota=r['GOLD_quota_pass'],GOLD_G2=r['GOLD_G2_pass'],minimum_G2=r['min_G2_margin_pu'],original_MPS=r['original_MPS'],margin_to_cap_EUR=r['cost_cap_margin_EUR'])
            if r['restricted_search']:c['geometry_check_sha256']=sha(d/'independent_fixed_voltage_review.json')
        cases[name]['additional_budget_witness']=c
    for d in G.glob('*_cosine_budget'):
        name=d.name.removesuffix('_cosine_budget');r=read(d/'independent_outcome_review.json')
        c=dict(termination=r['termination'],primal_count=r['result_count'],cost_cap_EUR2025=r['cost_cap_EUR2025'],point_cost_EUR2025=r.get('original_cost_EUR2025'),physical=r.get('physical_replay'),G2_min_pu=r.get('min_G2_margin_pu'),audit_sha256=sha(d/'independent_outcome_review.json'),previous_tight_fixed_cosine_certificate_sha256=sha(G/(name+'_cap')/'independent_fixed_cosine_certificate.json'))
        if r['result_count']:
            c.update(GOLD_P_KCL=r['GOLD_KCL_pass'],GOLD_quota=r['GOLD_quota_pass'],GOLD_G2=r['GOLD_G2_pass'],original_MPS=r['original_MPS'],geometry_check_sha256=sha(d/'independent_fixed_voltage_review.json'))
        cases[name]['corrected_cosine_budget_witness']=c
    for d in [*G.glob('*_inner'), *G.glob('*_inner_crossover'), *G.glob('*_inner_budget'), *G.glob('*_mix')]:
        name=d.name.split('_inner')[0].removesuffix('_mix');r=read(d/'independent_outcome_review.json')
        c=dict(termination=r['termination'],primal_count=r['result_count'],point_cost_EUR2025=r.get('original_cost_EUR2025'),physical=r.get('physical_replay'),G2_min_pu=r.get('min_G2_margin_pu'),audit_sha256=sha(d/'independent_outcome_review.json'))
        if r['result_count']:
            c.update(GOLD_P_KCL=r['GOLD_KCL_pass'],GOLD_quota=r['GOLD_quota_pass'],GOLD_G2=r['GOLD_G2_pass'],original_MPS=r['original_MPS'])
        label='inscribed_LP_search_crossover' if d.name.endswith('_crossover') else 'inscribed_LP_search'
        if d.name.endswith('_mix'):label='constructed_mix'
        if d.name.endswith('_inner_budget'):label='inscribed_budget'
        cases[name][label]=c
    for form,group in [('LPAC','LPAC'),('SOC-WR','SOC')]:
        pair={k:cases[group+'_'+k] for k in ('BASE','G2')}
        m=B/form/'independent_base_model_review.json'
        assert read(m)['base_mps_sha256']==pair['BASE']['historical_MPS_sha256']
        a=pair['BASE']['point'];b=pair['G2']['point']
        if a and b:
            v=b['annualized_EUR2025']-a['annualized_EUR2025']
            diff[form]=dict(G2_minus_BASE_EUR_per_year=v,percent_of_BASE_point=100*v/a['annualized_EUR2025'],role='new point-to-point arithmetic only')
        else:diff[form]=None
        bounds[form]=dict(G2_optimum_minus_BASE_optimum_lower_EUR_per_year=0,conditional_on='well-defined finite costs for the two original models',basis='G2 feasible region is contained in the corresponding BASE feasible region, with the identical objective',independent_row_deletion_review_sha256=sha(m),exact_global_upper_EUR_per_year=None,upper_status='no independently verified exact feasible G2 upper bound or cost-optimal interval established from these solves',conditional_BASEx_G2_candidate_difference=diff[form])
        candidates=[]
        for mode,rr in [('BASE',pair['BASE']),('G2',pair['G2'])]:
            eligible=[]
            for label in ('additional_budget_witness','corrected_cosine_budget_witness','inscribed_LP_search','inscribed_LP_search_crossover','constructed_mix','inscribed_budget'):
                v=rr.get(label,{})
                if v.get('primal_count') and v['GOLD_P_KCL'] and v['GOLD_quota'] and (v['GOLD_G2'] or mode=='BASE'):
                    eligible.append(v['point_cost_EUR2025'])
            if eligible:candidates.append((mode,min(eligible)))
        bounds[form]['tolerance_qualified_point_cost_upper_by_mode_EUR2025']=dict(candidates)
        if any(k=='G2' for k,v in candidates):
            ub=dict(candidates)['G2'];lb=pair['BASE']['analytical_objective_lower']['value_EUR2025']
            bounds[form]['tolerance_based_weak_G2_price_upper_EUR2025']=ub-lb
            bounds[form]['tolerance_bound_note']='Uses G2 numerical witness and analytical BASE objective lower bound; this is not an exact-arithmetic upper bound.'
    import math
    prior_base=read(B/'independent_base_pair_final.json')
    for form,group in [('LPAC','LPAC'),('SOC-WR','SOC')]:
        keynames=[group+'_BASE',group+'_G2'];L={};U={};upr={}
        for key in keynames:
            mode=key.split('_')[1];rr=cases[key]
            fallback=rr['analytical_objective_lower']
            lb=Fraction(int(fallback['numerator']),int(fallback['denominator']))
            best_lb=dict(value_EUR=math.floor(lb),audit_sha256=fallback['audit_sha256'],source='original exact variable-domain and linear-row bound')
            for d in sorted(G.glob(key+'_outer*')):
                p=d/'independent_outer_cost_bound.json'
                if not p.is_file():continue
                j=read(p)
                if j.get('classification')!='EXACT_LAGRANGE_LOWER_FOR_ORIGINAL_BINARY64_QCP':continue
                assert j['reviewer']=='/root/math_r' and j['original_native_mps_sha256'] in (rr['historical_MPS_sha256'],rr['solved_MPS_sha256'])
                f=Fraction(int(j['exact_bound_numerator']),int(j['exact_bound_denominator']))
                assert math.floor(f)==j['exact_bound_EUR_floor']
                if f>lb:
                    lb=f;best_lb=dict(value_EUR=math.floor(f),audit_sha256=sha(p),source=str(p.name),original_mps_sha256=j['original_native_mps_sha256'],outer_membership_review_sha256=j['outer_review_sha256'])
            L[mode]=math.floor(lb);rr['strongest_independent_exact_lower_bound']=best_lb
            ub=[]
            for label in ('additional_budget_witness','corrected_cosine_budget_witness','inscribed_LP_search','inscribed_LP_search_crossover','constructed_mix','inscribed_budget'):
                v=rr.get(label,{})
                if not v.get('primal_count') or not v['GOLD_P_KCL'] or not v['GOLD_quota'] or not v['physical']['strict_quota_met'] or (mode=='G2' and not v['GOLD_G2']):continue
                viol=v['physical']['largest_violations'];limits={'gen_MW':'gen_power_MW','fixed_hydro_MW':'native_hydro_power_MW','storage_MW':'storage_power_MW','added_MW':'new_dispatch_envelope_MW','dcline_MW':'DC_rating_MW'}
                if any(viol[x]['value']>read(qa.GOLD)['maxima'][y]['dimensioned_threshold'] for x,y in limits.items()):continue
                mat=v['original_MPS']
                if form=='SOC-WR':
                    dirs={'additional_budget_witness':'_budget_witness','corrected_cosine_budget_witness':'_cosine_budget','inscribed_LP_search':'_inner','inscribed_LP_search_crossover':'_inner_crossover','inscribed_budget':'_inner_budget','constructed_mix':'_mix'}
                    proof=G/(key+dirs[label])/'independent_original_angles.json'
                    ac=read(proof);assert ac['verified_rows']==17472 and ac['source_matrix_sha256']==rr['historical_MPS_sha256']
                    if ac['negative_original_rows']:
                        continue  # Strict satisfaction of the source angle rows distinguishes corrected and unrepaired witnesses.
                ub.append((math.ceil(v['point_cost_EUR2025']),label,v['audit_sha256']))
            if mode=='BASE':
                k='LPAC_voltage_witness' if form=='LPAC' else 'SOC-WR_feasibility'
                hist=prior_base['points'][k];assert hist['GOLD_active_KCL_diagnostic'] and hist['strict_quota']
                ub.append((math.ceil(hist['annualized_EUR2025']),'previous_BASE_zero_objective_witness',sha(B/k/'independent_base_point_review.json')))
            if ub:U[mode],label,h=min(ub);upr[mode]=dict(value_EUR=U[mode],source=label,audit_sha256=h)
        if 'G2' in U and ('BASE' not in U or U['G2']<U['BASE']):
            U['BASE']=U['G2'];upr['BASE']=dict(upr['G2'],inherited_from_G2=True)
        L['G2']=max(L.values())
        f=bounds[form];f['outward_whole_EUR_exact_lower_bounds']=L;f['outward_whole_EUR_numerical_upper_bounds']=upr
        f['premium_interval_tolerance_based_EUR_per_year']=dict(lower=max(0,L['G2']-U['BASE']) if 'BASE' in U else 0,upper=U['G2']-L['BASE'] if 'G2' in U else None)
        f['premium_interval_tolerance_based_percent_of_BASE_optimum']=dict(lower=max(0.,100*(L['G2']/U['BASE']-1)) if 'BASE' in U else 0.,upper=100*(U['G2']/L['BASE']-1) if 'G2' in U and L['BASE']>0 else None)
        f['price_interval_scope']='Exact arithmetic native-MPS dual lower bounds and independently replayed tolerance-qualified numerical upper witnesses; no exact arithmetic primal or optimality certificate asserted.'
    assert sha(G/'independent_outer_final.json')=='6ad7e671ca787df0ba8865c1a2f190e950c8d1855961073c9eb4654473f5ed88'
    report=dict(independent_MATH_lower_bound_index_sha256=sha(G/'independent_outer_final.json'),actual_reviewer_tools_sha256={f.name:sha(f) for f in sorted(G.glob('independent*.py'))},collector_sha256=sha(Path(__file__)),native_coefficient_interpretation='binary64 as supplied to the native solver',study='KW8 / 2013; 168 hours; 70 percent minimum weekly wind and PV; confirmed power-flow and state-dependent Q boxes; continuous commitments',case_sha256=sha(F/'AC_CASE/case.json'),cases=cases,price_bounds=bounds,GOLD_diagnosis_source_sha256=sha(qa.GOLD),reference_free_BASE_study_sha256=sha(B/'independent_base_pair_final.json'),reference_original_G2_study_sha256=sha(F/'independent_final_week_review.json'),solver_status_scope='Numerical barrier status belongs to the solved native model. An iteration objective does not certify a dual feasible point.',GOLD_thresholds={k:read(qa.GOLD)['maxima'][k]['dimensioned_threshold'] for k in ('original_KCL_MW','weekly_quota_MWh','G2_row_pu')},reviewed_utc=datetime.datetime.now(datetime.timezone.utc).isoformat())
    write(G/'independent_gold_pair_final.json',report)
if __name__=='__main__':run()

