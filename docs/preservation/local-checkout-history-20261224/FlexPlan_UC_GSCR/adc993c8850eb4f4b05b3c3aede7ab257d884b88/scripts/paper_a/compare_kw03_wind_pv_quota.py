"""Compare SHA-bound KW-3 runs and replay the quota, costs and hourly energy balance."""
import argparse
from collections import defaultdict
import csv
import hashlib
import json
from math import fsum
from pathlib import Path

WIND_PV = {"onwind", "offwind-ac", "offwind-dc", "solar"}
CASE = "e0f701dfaec2daf5e18170663640fc8ec4893fa5b887fec3aa8ed01f8f646ea2"


def load_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def aggregate_dispatch(path, baseline=False):
    columns = ("generation_MW", "charge_MW", "discharge_MW") if baseline else (
        "gen_MW", "charge_MW", "discharge_MW")
    totals = defaultdict(lambda: [0., 0., 0.])
    hours = defaultdict(list)
    for row in load_csv(path):
        power = [float(row[c] or 0.) for c in columns]
        for i, value in enumerate(power):
            totals[row["carrier"]][i] += value
        hours[row["timestamp" if baseline else "ts"]].append(power[0] - power[1] + power[2])
    if len(hours) != 168:
        raise ValueError("Expected 168 distinct hourly snapshots")
    return dict(sorted(totals.items())), {t: fsum(values) for t, values in hours.items()}


def expansion(directory, prefix):
    result = defaultdict(float)
    if prefix:
        for row in load_csv(directory / (prefix + "expansion.csv")):
            result[row["carrier"]] += float(row["new_MW"])
    else:
        for row in load_csv(directory / "block_expansion.csv"):
            result[row["carrier"]] += int(row["new_blocks"]) * float(row["block_MW"])
        for row in load_csv(directory / "renewable_expansion.csv"):
            added = float(row["added_MW"])
            if not -1e-6 <= added <= float(row["native_cap_MW"]) - float(row["existing_MW"]) + 1e-6:
                raise ValueError("Renewable expansion exceeds its bound")
            result[row["carrier"]] += added
    return {k: v for k, v in sorted(result.items()) if abs(v) > 1e-6}


def read_run(directory, expected_hours, load, pct, gscr, prefix=""):
    receipt = directory / (prefix + "run_summary.json")
    raw = receipt.read_bytes()
    s = json.loads(raw)
    if s["case_sha256"] != CASE:
        raise ValueError(f"Unexpected case identity at {receipt}")
    if pct is not None and (s["quota_pct"] != pct or s["gscr_rows_removed"] != (0 if gscr else 6216)):
        raise ValueError(f"Unexpected quota or gSCR identity at {receipt}")
    row = dict(quota_pct=pct, gscr=gscr, status=s.get("status", s.get("termination_status")),
               primal_status=s["primal_status"], result_count=s["result_count"], solve_time_s=s["solve_time_s"],
               best_bound_EUR2025=s.get("best_bound_EUR2025", s.get("objective_bound_EUR2025")),
               receipt_sha256=hashlib.sha256(raw).hexdigest())
    if not s["result_count"]:
        return row
    d, hours = aggregate_dispatch(directory / (prefix + "dispatch.csv"), bool(prefix))
    if hours.keys() != expected_hours.keys():
        raise ValueError("Mismatched replay chronology")
    residual = max(abs(hours[t] - demand) for t, demand in expected_hours.items())
    if residual > 0.01:
        raise ValueError(f"Energy balance error: {residual} MW")
    production = fsum(d[k][0] for k in WIND_PV)
    if pct is not None and (production < pct * load / 100 - 0.05 or abs(production - s["wind_pv_MWh"]) > 0.05):
        raise ValueError("Quota replay failed")
    opex = s.get("weekly_opex_EUR2025", s.get("weekly_operation_EUR2025"))
    capex = s["annualized_capex_EUR2025"]
    if abs(capex + 52 * opex - s["objective_EUR2025"]) > 1.0:
        raise ValueError("Objective replay failed")
    row.update(objective_EUR2025=s["objective_EUR2025"], capex_EUR2025=capex,
               weekly_opex_EUR2025=opex, reported_relative_gap=s["relative_gap"], wind_pv_share_pct=100*production/load,
               wind_pv_MWh=production, expansion_MW=expansion(directory, prefix),
               dispatch_MWh=d, max_system_balance_residual_MW=residual,
               minimum_gscr_slack_pu=s.get("minimum_gscr_slack_pu"),
               negative_gscr_rows=s.get("negative_gscr_rows"), warm_start=s.get("warm_start"))
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kw03_directory", type=Path)
    parser.add_argument("new_run_directory", type=Path)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    root = args.kw03_directory
    _, hours = aggregate_dispatch(root / "gurobi_feas_dispatch.csv", True)
    load = fsum(hours.values())
    runs = {
        "baseline_with_gscr": read_run(root, hours, load, None, True, "gurobi_feas_"),
        "baseline_without_gscr": read_run(root / "COMPARE_GSCR_01", hours, load, None, False, "no_gscr_"),
    }
    for pct in (50, 60, 70):
        for flag in ("with_gscr", "without_gscr"):
            directory = (root / "WIND_PV_50_ANNUAL_02" / ("with_gscr_feas_search" if flag == "with_gscr" else flag)
                         if pct == 50 else args.new_run_directory / str(pct) / flag)
            if (directory / "run_summary.json").is_file():
                runs[f"{pct}_{flag}"] = read_run(directory, hours, load, pct, flag == "with_gscr")
    # The separate 40-minute run of the same 50% G1 model provides a stronger bound.
    alternate_receipt = root / "WIND_PV_50_ANNUAL_02" / "with_gscr_restart" / "run_summary.json"
    alternate = json.loads(alternate_receipt.read_bytes())
    primary = runs["50_with_gscr"]
    assert alternate["case_sha256"] == CASE and alternate["quota_pct"] == 50 and alternate["gscr_rows_removed"] == 0
    assert alternate["objective_EUR2025"] >= primary["objective_EUR2025"]
    primary["strongest_bound_EUR2025"] = max(primary["best_bound_EUR2025"], alternate["best_bound_EUR2025"])
    primary["strongest_bound_receipt_sha256"] = hashlib.sha256(alternate_receipt.read_bytes()).hexdigest()
    result = {"case_sha256": CASE, "hours": 168, "weekly_load_MWh": load,
              "annualization_factor": 52, "dispatch_MWh_columns": ["generation", "charge", "discharge"], "runs": runs}
    args.report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    for name, row in runs.items():
        print(name, row["status"], row.get("objective_EUR2025"), row["best_bound_EUR2025"], row.get("wind_pv_share_pct"))


if __name__ == "__main__":
    main()
