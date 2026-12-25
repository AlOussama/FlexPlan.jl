"""Independent verification of a BASE solution in original G2 study coordinates.

Usage: python independent_base_point.py FORMULATION RESULT_FOLDER
The result folder must be inside the BASE study. No solver is invoked.
"""
import collections
import csv
import hashlib
import json
import math
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parent
STUDY = ROOT.parent
PHYSICS = STUDY / "CONFIRMED_QBOX"
RAW = Path("D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv")
GOLD = STUDY.parent / "PAPER_A_BUNDLE_20261123_GOLD01/02_final_rows/WK08-70-G2-LP.json"
DATES = STUDY.parent / "TECH_FULL37_FIVE_WEEKS_RE50_20261115_01/AP1_EXPORT/week_8/case_manifest.json"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_bytes())


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def evaluate_native(path, x, scale):
    names, senses, lookup = [], [], {}
    lower = np.zeros(len(x))
    upper = np.full(len(x), np.inf)
    section = None
    with path.open("rb") as stream:
        for line in stream:
            if line.startswith(b"*") or not line.strip():
                continue
            fields = line.split()
            if not line[:1].isspace():
                section = fields[0]
                if section == b"COLUMNS":
                    activity = np.zeros(len(names))
                    rhs = np.zeros(len(names))
                    quadratic = np.zeros(len(names), dtype=bool)
                elif section == b"QCMATRIX":
                    position = lookup[fields[1]]
                    quadratic[position] = True
                elif section not in (b"NAME", b"ROWS", b"RHS", b"BOUNDS", b"ENDATA", b"OBJSENSE"):
                    raise ValueError(("Unexpected MPS section", section))
                continue
            if section == b"ROWS":
                sense, name = fields
                assert name not in lookup
                lookup[name] = len(names)
                names.append(name)
                senses.append(sense)
            elif section == b"COLUMNS":
                v = x[int(fields[0][1:])]
                for name, token in zip(fields[1::2], fields[2::2]):
                    activity[lookup[name]] += float(token) * v
            elif section == b"RHS":
                for name, token in zip(fields[1::2], fields[2::2]):
                    rhs[lookup[name]] = float(token)
            elif section == b"QCMATRIX":
                v = x[int(fields[0][1:])]
                for col, token in zip(fields[1::2], fields[2::2]):
                    activity[position] += v * x[int(col[1:])] * float(token)
            elif section == b"BOUNDS":
                kind, _, column = fields[:3]
                i = int(column[1:])
                if kind == b"FR":
                    lower[i], upper[i] = -np.inf, np.inf
                elif kind == b"MI":
                    lower[i] = -np.inf
                elif kind == b"PL":
                    upper[i] = np.inf
                elif kind == b"FX":
                    lower[i] = upper[i] = float(fields[3])
                elif kind == b"LO":
                    lower[i] = float(fields[3])
                elif kind == b"UP":
                    upper[i] = float(fields[3])
                else:
                    raise ValueError(("Unexpected bound code", kind))
            elif section == b"OBJSENSE":
                assert fields[0] in (b"MIN", b"MINIMIZE")
    residual = activity - rhs
    s = np.asarray(senses)
    assert np.count_nonzero(s == b"N") == 1
    objective = float(residual[s == b"N"][0]) * scale
    violation = np.zeros(len(names))
    for sense in (b"E", b"L", b"G"):
        mask = s == sense
        values = residual[mask]
        violation[mask] = np.abs(values) if sense == b"E" else np.maximum(0, values if sense == b"L" else -values)
    max_bound = float(max(0., np.max(lower-x), np.max(x-upper)))
    witness = int(np.argmax(violation))
    return dict(annualized_EUR2025=objective, max_linear_constraint_violation=float(np.max(violation[~quadratic])),
                max_quadratic_constraint_violation=float(np.max(violation[quadratic])), max_bound_violation=max_bound,
                worst_native_row=names[witness].decode(), max_any_constraint_violation=float(violation[witness]))


def affine_metrics(source, primal):
    products = collections.defaultdict(list)
    constants = set()
    for row in rows(source / "audit_terms.csv"):
        key = row["metric"], int(row["hour"]), row["id"]
        i = int(row["index"])
        if i == 0:
            assert key not in constants
            constants.add(key)
        products[key].append(primal[i] * float(row["coefficient"]))
    assert constants == set(products)
    return {k: math.fsum(v) for k, v in products.items()}


def physical_metrics(source, case, primal, affine):
    network = case["nw"]
    buses = {r["name"]: str(k) for k, r in network["1"]["bus"].items()}
    generator_file = RAW / "generators.csv"
    wind_file = RAW / "generators-p_max_pu.csv"
    dates_file = RAW / "snapshots.csv"
    assert sha(generator_file) == "20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8"
    assert sha(wind_file) == "45336cff93e75ffc9a1a5aae2bc3e8ad8f7054b2f8bcb267d25607c73cc45f46"
    assert sha(dates_file) == "1dbf7e7d9522f6e43223b21a9e3a4a9a1c9314ef4866897a632c26512d95ddd4"
    asset = {r["name"]: r for r in rows(generator_file)}
    source_times = {r["snapshot"].replace("T", " "):r[""] for r in rows(dates_file)}
    times = {source_times[s]:i for i,s in enumerate(read(DATES)["selected_snapshots"], 1)}
    availability = {times[r[""]]:r for r in rows(wind_file) if r[""] in times}
    assert len(availability) == 168
    renewables = {"onwind","solar","offwind-ac","offwind-dc"}
    balances = collections.defaultdict(list)
    total_load, generation = [], []
    extrema = {}
    counted = collections.Counter()

    def track(metric, value, witness):
        counted[metric] += 1
        if metric not in extrema or value > extrema[metric][0]:
            extrema[metric] = (value, witness)

    for hour in range(1,169):
        snap = network[str(hour)]
        assert snap["baseMVA"] == 100 and snap["time_elapsed"] == 1 and not snap["switch"] and not snap["shunt"]
        for load in snap["load"].values():
            bus = str(load["load_bus"])
            balances["P",hour,bus].append(load["pd"])
            balances["Q",hour,bus].append(load["qd"])
            total_load.append(100 * load["pd"])
    for row in rows(source / "terminal_coordinates.csv"):
        kind, idx = row["type"], row["id"]
        hour, end = int(row["hour"]), row["end_bus"]
        snap = network[str(hour)]
        p = primal[int(row["p_index"])]
        q = primal[int(row["q_index"])]
        on = primal[int(row["online_index"])]
        witness = [hour,idx,end]
        sign = 1
        if kind in ("branch","dcline"):
            obj = snap[kind][idx]
            bus = end
            assert int(end) in (obj["f_bus"],obj["t_bus"])
            if kind == "branch":
                assert float(row["rating_pu"]) == obj["rate_a"]
                track("branch_end_MVA",100*(math.hypot(p,q)-obj["rate_a"]),witness)
            else:
                side = "f" if int(end)==obj["f_bus"] else "t"
                lo,hi = obj["pmin"+side],obj["pmax"+side]
                track("dcline_MW",100*max(lo-p,p-hi),witness)
                track("dcline_MVAr",100*max(obj["qmin"+side]-q,q-obj["qmax"+side]),witness)
        elif kind == "added":
            obj = asset[idx]
            assert obj["carrier"] in ("solar","onwind")
            bus = buses[obj["bus"]]
            sign = -1
            generation.append(100*p)
            track("added_MW",100*max(-p,p-on*float(availability[hour][idx])/100),witness)
            track("added_MVAr",100*abs(q)-0.4*on,witness)
        else:
            obj = snap["storage" if kind == "fixed_hydro" else kind][idx]
            if kind == "gen":
                bus = str(obj["gen_bus"])
                sign = -1
                hi = obj["a_res"] if obj["source_class"]=="GFL" or obj["carrier"] in renewables|{"ror"} else obj.get("p_max_pu",1.)
                online = obj["p_block_max"]*on
                lo,hi = obj.get("p_min_pu",0.)*online, hi*online
                if obj["carrier"] in renewables:
                    generation.append(100*p)
            else:
                bus = str(obj["storage_bus"])
                if kind == "fixed_hydro":
                    lo,hi = -obj["discharge_rating"], obj["charge_rating"]
                else:
                    assert kind in ("storage","ne_storage")
                    hi = obj["p_block_max"]*on
                    lo = -hi
            track(kind+"_MW",100*max(lo-p,p-hi),witness)
            qlo = obj["qmin"] if kind=="fixed_hydro" else obj["q_block_min"]*on
            qhi = obj["qmax"] if kind=="fixed_hydro" else obj["q_block_max"]*on
            track(kind+"_MVAr",100*max(qlo-q,q-qhi),witness)
        balances["P",hour,bus].append(sign*p)
        balances["Q",hour,bus].append(sign*q)
    assert counted["branch_end_MVA"]==17472 and counted["dcline_MW"]==14448
    assert counted["gen_MW"]==43512 and counted["fixed_hydro_MW"]==4536
    assert counted["storage_MW"]==15792 and counted["added_MW"]==12432
    for k, terms in balances.items():
        residual = math.fsum(terms)
        assert abs(residual - affine[k]) < 1e-8
        track(k[0]+"_KCL_MW" if k[0]=="P" else "Q_KCL_MVAr",abs(residual)*100,list(k[1:]))
    wind,load = math.fsum(generation),math.fsum(total_load)
    assert math.isclose(wind,affine["wind_pv",0,"0"],rel_tol=1e-12)
    return dict(wind_pv_MWh=wind,demand_MWh=load,wind_pv_percent=100*wind/load,
                quota_margin_MWh=wind-0.7*load,strict_quota_met=wind>=0.7*load,
                largest_violations={k:{"value":max(0,v),"witness":w} for k,(v,w) in extrema.items()},
                coordinate_counts=dict(counted))


def review(formulation, run_name):
    assert formulation in ("LPAC","SOC-WR")
    model = ROOT / formulation
    result = (ROOT / run_name).resolve()
    assert ROOT in result.parents
    native_input = model / "native.mps"
    previous = PHYSICS / (formulation+"_native")
    out = read(result / "outcome.json")
    model_qa = read(model / "independent_base_model_review.json")
    scaling = read(result / "independent_angle_equivalence.json")
    assert scaling["status"]=="PASS_IDENTICAL_FEASIBLE_SET_IN_EXACT_ARITHMETIC"
    assert scaling["parent_mps"]==sha(native_input)==model_qa["base_mps_sha256"]
    assert out["mps_sha256"]==scaling["scaled_mps"]==sha(result / "native.mps")
    assert out["primal_sha256"] == sha(result / "primal.csv")
    assert out["native_primal_sha256"] == sha(result / "native_primal.npy")
    assert out["formulation"] == formulation and out["result_count"] > 0
    pipeline = read(model / "export.json")
    assert sha(model / "profile.json")==pipeline["profile_sha256"]
    assert sha(model / "native_columns.csv")==pipeline["native_columns_sha256"]
    profile=read(model / "profile.json")
    assert profile["G2_rows"]==0 and profile["added_project_Q_rows"]==24864 and profile["discrete_after_relaxation"]==0
    assert pipeline["native_mps_sha256"]==scaling["parent_mps"]
    original_case = PHYSICS / "AC_CASE/case.json"
    assert sha(original_case)==out["case_sha256"]==model_qa["source_case_sha256"]
    native = np.load(result / "native_primal.npy",allow_pickle=False)
    assert len(native)==pipeline["variables"] and np.isfinite(native).all()
    mapping = {int(r["index"]):int(r["native"]) for r in rows(model/"native_columns.csv")}
    x = {0:1.}
    for r in rows(result/"primal.csv"):
        i = int(r["index"])
        value = float(r["value"])
        assert i not in x and native[mapping[i]]==value and math.isfinite(value)
        x[i]=value
    assert set(x)-{0} == set(mapping)
    matrix = evaluate_native(native_input, native, pipeline["objective_divisor"])
    scaled_matrix = evaluate_native(result/"native.mps",native,pipeline["objective_divisor"])
    vals = affine_metrics(previous,x)
    physical = physical_metrics(previous,read(original_case),x,vals)
    cost = vals["cost",0,"0"]
    assert math.isclose(cost,out["annualized_EUR2025"],rel_tol=5e-12)
    assert math.isclose(cost,matrix["annualized_EUR2025"],rel_tol=2e-11)
    if "native_constraint_violation" in out:
        assert abs(out["native_constraint_violation"]-scaled_matrix["max_any_constraint_violation"]) < 1e-6*max(1,out["native_constraint_violation"])
        assert abs(out["bound_violation"]-matrix["max_bound_violation"])<1e-8*max(1,out["bound_violation"])
    scores = {(hour,int(region)):margin for (label,hour,region),margin in vals.items() if label=="G2"}
    assert len(scores)==6216
    h,r=min(scores,key=scores.get)
    threshold = read(GOLD)["maxima"]["G2_row_pu"]["dimensioned_threshold"]
    failing = [(hour,region) for (hour,region),margin in scores.items() if margin < -threshold]
    purpose=out.get("objective_kind","annualized_cost")
    assert purpose in ("annualized_cost","feasibility_zero")
    if purpose=="feasibility_zero":
        log=(result/"native_solver.log").read_text(encoding="utf8",errors="replace")
        assert out["dual_reductions"]==0 and "DualReductions" in log
        assert ("0 linear objective coefficients" in log or "0 linear objective" in log)
    result_data = dict(objective_kind=purpose,original_cost_role="post_hoc_evaluation_only" if purpose=="feasibility_zero" else "cost_objective",status="INDEPENDENT_BASE_POINT_CHECKED",reviewer="/root/qa_week",formulation=formulation,
                       solver_termination=out["termination"],original_MPS=matrix,scaled_MPS=scaled_matrix,angle_equivalence_receipt_sha256=sha(result/"independent_angle_equivalence.json"),physical_replay=physical,
                       annualized_EUR2025_source_terms=cost,post_hoc_G2={"rows":len(scores),"enforced":False,
                       "minimum_margin_pu":scores[h,r],"worst_hour":h,"worst_certificate_ordinal":r,
                       "rows_below_zero":sum(v<0 for v in scores.values()),"hours_below_zero":len({key[0] for key,v in scores.items() if v<0}),
                       "regions_below_zero":len({key[1] for key,v in scores.items() if v<0}),"GOLD_diagnostic_threshold_pu":threshold,
                       "rows_below_negative_GOLD_threshold":len(failing),"hours_below_negative_GOLD_threshold":len({key[0] for key in failing}),
                       "regions_below_negative_GOLD_threshold":len({key[1] for key in failing})},
                       evidence_sha256=dict(base_mps=sha(native_input),native_primal=out["native_primal_sha256"],
                       JuMP_primal=out["primal_sha256"],native_log=sha(next(path for path in (result/"native_solver.log",result/"mosek.log") if path.is_file())),outcome=sha(result/"outcome.json"),
                       model_review=sha(model/"independent_base_model_review.json"),physical_case=sha(original_case),
                       original_G2_terms=sha(previous/"audit_terms.csv"),original_terminals=sha(previous/"terminal_coordinates.csv"),
                       reviewer_code=sha(Path(__file__).resolve())))
    dest=result/"independent_base_point_review.json"
    with dest.open("x", encoding="utf-8") as stream:
        json.dump(result_data,stream,indent=2,allow_nan=False)
        stream.write("\n")
    print(dest,sha(dest),cost,physical["wind_pv_percent"],result_data["post_hoc_G2"],matrix)


if __name__ == "__main__":
    review(*sys.argv[1:])
