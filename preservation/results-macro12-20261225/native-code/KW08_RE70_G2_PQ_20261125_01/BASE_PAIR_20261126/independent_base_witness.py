"""Independently evaluate a restricted witness-search point on the full BASE model."""
import math
import sys
from pathlib import Path
import numpy as np
from independent_base_point import ROOT, PHYSICS, sha, read, rows, physical_metrics, affine_metrics, evaluate_native


def bounds_from_mps(file, count):
    lo, hi = np.zeros(count), np.full(count, np.inf)
    active = False
    with file.open("rb") as stream:
        for line in stream:
            if not line.strip() or line.startswith(b"*"):
                continue
            fields = line.split()
            if not line[:1].isspace():
                if active:
                    break
                active = fields[0] == b"BOUNDS"
            elif active:
                kind,_,name=fields[:3]
                i=int(name[1:])
                if kind in (b"LO",b"FX"):
                    lo[i] = float(fields[3])
                if kind in (b"UP",b"FX"):
                    hi[i] = float(fields[3])
                if kind in (b"FR",b"MI"):
                    lo[i] = -np.inf
                if kind in (b"FR",b"PL"):
                    hi[i] = np.inf
                assert kind in (b"LO",b"UP",b"FX",b"FR",b"MI",b"PL")
    return lo,hi


def review(form,run_name):
    assert form in ("LPAC","SOC-WR")
    run = (ROOT / run_name).resolve()
    assert ROOT in run.parents
    model = ROOT/form
    original = PHYSICS/(form+"_native")
    report = read(run/"outcome.json")
    restricted = report["restricted_witness_search"]
    assert report["objective_kind"]=="feasibility_zero" and report["dual_reductions"]==0
    assert report["result_count"]>0
    assert sha(run/"native_primal.npy")==report["native_primal_sha256"]
    assert sha(run/"primal.csv")==report["primal_sha256"]
    assert sha(model/"native.mps")==report["mps_sha256"]==read(model/"independent_base_model_review.json")["base_mps_sha256"]
    assert report["case_sha256"]==sha(PHYSICS/"AC_CASE/case.json")
    anchor_paths=[d/"native_primal.npy" for d in PHYSICS.iterdir() if d.is_dir() and (d/"native_primal.npy").exists() and sha(d/"native_primal.npy")==restricted["reference_sha256"]]
    assert len(anchor_paths)==1
    anchor=np.load(anchor_paths[0],allow_pickle=False)
    v=np.load(run/"native_primal.npy",allow_pickle=False)
    assert v.shape==anchor.shape and np.isfinite(v).all()
    lb,ub=bounds_from_mps(model/"native.mps",len(v))
    center=np.clip(anchor,lb,ub)
    delta=restricted["absolute_radius"]+restricted["relative_radius"]*abs(center)
    search_lo=np.maximum(lb,center-delta)
    search_hi=np.minimum(ub,center+delta)
    assert np.count_nonzero(search_lo>lb)==restricted["tightened_lower"]
    assert np.count_nonzero(search_hi<ub)==restricted["tightened_upper"]
    search_excess=float(max(0,np.max(search_lo-v),np.max(v-search_hi)))
    assert math.isclose(report["bound_violation"],search_excess,abs_tol=1e-9)
    original_metrics=evaluate_native(model/"native.mps",v,read(model/"export.json")["objective_divisor"])
    assert math.isclose(original_metrics["max_any_constraint_violation"],report["native_constraint_violation"],abs_tol=1e-8)
    mapping={int(r["index"]):int(r["native"]) for r in rows(model/"native_columns.csv")}
    x={0:1.}
    for r in rows(run/"primal.csv"):
        i=int(r["index"])
        value=float(r["value"])
        assert i not in x and value==v[mapping[i]]
        x[i]=value
    assert set(x)-{0}==set(mapping)
    terms=affine_metrics(original,x)
    physical=physical_metrics(original,read(PHYSICS/"AC_CASE/case.json"),x,terms)
    cost=terms["cost",0,"0"]
    assert math.isclose(cost,report["annualized_EUR2025"],rel_tol=5e-12)
    assert math.isclose(cost,original_metrics["annualized_EUR2025"],rel_tol=2e-11)
    g2={(h,int(region)):z for (metric,h,region),z in terms.items() if metric=="G2"}
    assert len(g2)==6216
    witness=min(g2,key=g2.get)
    violated=[k for k,z in g2.items() if z < -1e-6]
    output={"status":"INDEPENDENT_RESTRICTED_SEARCH_POINT_REPLAYED_ON_FULL_BASE","reviewer":"/root/qa_week",
            "objective_kind":"feasibility_zero","full_base_original_metrics":original_metrics,"physical_replay":physical,
            "annualized_cost_posthoc_only_EUR2025":cost,"neighborhood":{**restricted,"max_search_bound_violation":search_excess},
            "post_hoc_G2":{"rows":len(g2),"minimum_margin_pu":g2[witness],"worst_hour":witness[0],"worst_ordinal":witness[1],
            "rows_below_zero":sum(z<0 for z in g2.values()),"rows_below_minus_1e_minus_6":len(violated),"hours_below_minus_1e_minus_6":len({h for h,i in violated})},
            "sha256":{"outcome":sha(run/"outcome.json"),"native_primal":sha(run/"native_primal.npy"),"jump_primal":sha(run/"primal.csv"),
            "base_mps":sha(model/"native.mps"),"study_case":report["case_sha256"],"source_terms":sha(original/"audit_terms.csv"),
            "source_terminals":sha(original/"terminal_coordinates.csv"),"source_anchor":sha(anchor_paths[0]),"code":sha(Path(__file__).resolve()),"helper":sha(ROOT/"independent_base_point.py")}}
    from json import dump
    target=run/"independent_base_point_review.json"
    with target.open("x",encoding="utf-8") as stream:
        dump(output,stream,indent=2,allow_nan=False)
        stream.write("\n")
    print(sha(target),physical["wind_pv_percent"],original_metrics,output["post_hoc_G2"])


if __name__=="__main__":
    review(*sys.argv[1:])
