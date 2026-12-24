"""Reuse the independently qualified and ordered R3 physical arrays for S0."""
import csv
import json
import math
import sys
from pathlib import Path

import numpy as np

from matrix_s0_original_affine import METHODS, aggregate, digest, evaluate, write_csv

CASE_HASH = "66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b"
ARCHIVE_REPORT_HASH = "c2329c26e13ca3056f4f7d5c3219c2e1afd9d8d3476956f249bbcc7fd9f9a92b"
TAGS = {"LPAC": "LPAC", "SOC-WR": "SOC", "QCRM": "QCRM"}
ANCHOR_VECTORS = {
    "LPAC": {"BASE": "LPAC_BASE_polished", "G2": "LPAC_G2_polished"},
    "SOC-WR": {"BASE": "SOC_BASE_mix", "G2": "SOC_G2_polished"},
}


def read_json(path):
    return json.loads(path.read_bytes())


def state_record(run_id, time, alpha, scope, values):
    status, b_min, eig, gamma, domain, ratio = values
    return {
        "source_run_id": run_id, "timestamp": time, "alpha": alpha,
        "scope_key": scope, **status, "eigmin_B_pu": b_min,
        "eigmin_M_pu": eig, "gamma": gamma, "gamma_status": domain,
        "gamma_minus_alpha": None if gamma is None else gamma - alpha,
        "min_LOCAL_ratio": ratio,
    }


def hourly_records(run_id, times, b, p, indices, r):
    states = []
    for h, time in enumerate(times):
        for alpha in (1, 2, 3):
            hour = []
            for island_id, idx in indices.items():
                values = evaluate(b[h][np.ix_(idx, idx)], p[h, idx], r[idx], alpha)
                hour.append(state_record(run_id, time, alpha, "island-hour:" + island_id, values))
            statuses = {
                method: (all(s[method] for s in hour)
                         if all(s[method] is not None for s in hour) else None)
                for method in METHODS
            }
            gamma_values = [s["gamma"] for s in hour if s["gamma"] is not None]
            undefined = {s["gamma_status"] for s in hour} - {"DEFINED", "ZERO_EXPOSURE"}
            if any(s["gamma_status"] == "ZERO_EXPOSURE" and s["G0"] is False for s in hour):
                undefined.add("EXPOSURE_FREE_COMPLEMENT_NOT_PSD")
            gamma = min(gamma_values) if gamma_values and not undefined else None
            domain = "|".join(sorted(undefined)) if undefined else ("DEFINED" if gamma is not None else "ZERO_EXPOSURE")
            b_min = min(s["eigmin_B_pu"] for s in hour)
            eigen = min(s["eigmin_M_pu"] for s in hour)
            ratios = [s["min_LOCAL_ratio"] for s in hour if s["min_LOCAL_ratio"] is not None]
            values = (statuses, b_min, eigen, gamma, domain, min(ratios) if ratios else None)
            states.extend((*hour, state_record(run_id, time, alpha, "system-hour", values)))
    return states


def extract(root, output):
    witness = root / "SCI_GOLD_AC_DIRECT_02_LOCAL_20261127_02"
    source = root / "KW08_RE70_G2_PQ_20261125_01"
    case = source / "CONFIRMED_QBOX/AC_CASE/case.json"
    report = witness / "PHYSICAL_MATRIX_RECONSTRUCTION.json"
    assert digest(case) == CASE_HASH
    assert digest(report) == ARCHIVE_REPORT_HASH
    data = read_json(case)
    assert data["baseMVA"] == 100 and len(data["nw"]) == 168
    net = data["paper_a_network"]
    buses = net["retained_physical_buses"]
    b0 = np.asarray(net["B0_reference_pu"])
    spec = data["paper_a_extension"]["full37_specification"]
    assert buses == spec["g2_bus_order"]
    r = np.array(spec["g2_r"])
    assert np.isfinite(r).all() and np.all(r > 0)
    assert len(buses) == 37 and sorted(bus for island in net["network_islands"] for bus in island) == sorted(buses)
    indices = {min(island): [buses.index(bus) for bus in island] for island in net["network_islands"]}
    assert len(indices) == 7
    times = [data["nw"][str(i)]["snapshot_id"] for i in range(1, 169)]
    assert len(set(times)) == len(times) == 168 and sorted(times) == times

    counts = []
    inventory = []
    for tag, record in read_json(report).items():
        assert record["status"] == "PASS" and record["max_variable_coefficient_difference"] == 0
        accepted_path = witness / "reused_points" / (TAGS[tag] + "_G0") / "independent_original_dyadic.json"
        accepted = read_json(accepted_path)
        assert accepted["qualified"] and accepted["source_case_sha256"] == CASE_HASH
        assert accepted["native_primal_sha256"] == record["native_primal_sha256"]
        frozen_path = source / "DIRECT_GSCR_PM0217_01" / (tag + "_G3")
        for name, expected in record["input_hashes"].items():
            assert digest(frozen_path / name) == expected, (tag, name)
        arrays_path = witness / record["physical_arrays_file"]
        assert digest(arrays_path) == record["physical_arrays_sha256"]
        with np.load(arrays_path, allow_pickle=False) as stored:
            b, p, m, ledger = (stored[k] for k in ("B", "S_diag", "M", "original_ledger_M"))
        assert b.shape == m.shape == ledger.shape == (168, 37, 37) and p.shape == (168, 37)
        i, j = np.where(~np.eye(37, dtype=bool))
        assert np.max(np.abs(b[:, i, j] - b0[i, j])) <= 1e-10
        err = np.max(np.abs(m - ledger))
        assert err == record["physical_vs_original_M_max_abs"] and err <= 1e-9
        assert np.array_equal(m[:, i, j], b[:, i, j])
        assert np.array_equal(m[:, range(37), range(37)], b[:, range(37), range(37)] - p)
        run_id = f"R3-{tag}-G0"
        states = hourly_records(run_id, times, b, p, indices, r)
        counts.extend(aggregate(run_id, states))
        path = output / f"{run_id}_strength_hour.csv"
        write_csv(path, states)
        inventory.append({
            "source_run_id": run_id, "source_hash": digest(accepted_path),
            "case_sha256": CASE_HASH, "availability": "QUALIFIED_ARCHIVED_AFFINE_STATE",
            "saved_hours": 168, "islands": 7, "derived_file": path.name,
            "derived_sha256": digest(path),
            "secondary_saved_matrix_sha256": record["physical_arrays_sha256"],
            "saved_B_max_abs_delta_pu": None, "saved_p_max_abs_delta_pu": None,
            "saved_M_max_abs_delta_pu": err,
        })
    assert {row["source_run_id"] for row in inventory} == {f"R3-{tag}-G0" for tag in TAGS}
    write_csv(output / "S0_ORIGINAL_AFFINE_CROSS_FEASIBILITY.csv", counts)
    write_csv(output / "S0_ORIGINAL_AFFINE_INVENTORY.csv", inventory)

    coverage = []
    for tag in TAGS:
        for method in ("BASE", "G0", "G2", "G3"):
            run_id = f"R3-{tag}-{method}"
            canonical = f"R3-{tag}-G0"
            mapped = None
            if method == "G0":
                disposition = "INCLUDED_QUALIFIED_SAVED_AFFINE_STATE"
                mapped = canonical
            elif tag == "QCRM" and method != "G3":
                accepted = read_json(witness / "reused_points" / f"QCRM_{method}" / "independent_original_dyadic.json")
                donor = read_json(witness / "reused_points" / "QCRM_G0" / "independent_original_dyadic.json")
                for field in ("source_case_sha256", "native_primal_sha256", "original_axis_sha256", "source_metric_sha256"):
                    assert accepted[field] == donor[field], field
                disposition = "EXACT_SAME_SAVED_DONOR_STATE_NO_DUPLICATE"
                mapped = canonical
            elif method == "G3":
                disposition = "SENSITIVITY_ONLY_OR_NO_ACCEPTED_GOLD_STATE"
            else:
                disposition = "POINT_RECEIPT_PRESENT_BUT_NO_INDEPENDENT_B_P_ARRAY_BIND_IN_THIS_EXPORT"
            coverage.append({"planned_position_id": run_id, "mapped_state": mapped, "disposition": disposition})
    write_csv(output / "S0_PQ_COVERAGE.csv", coverage)


def extract_additional(root, output):
    """Evaluate four exact saved vectors using archived selector reconstruction."""
    witness = root / "SCI_GOLD_AC_DIRECT_02_LOCAL_20261127_02"
    source = root / "KW08_RE70_G2_PQ_20261125_01"
    oracle = witness / "review_scripts/physical_matrix_review.py"
    assert digest(oracle) == "f665dec1f36f3ea24c7c016cd43efec1f917c1de1cf8573c33c4bdc1cda48641"
    assert digest(source / "CONFIRMED_QBOX/AC_CASE/case.json") == CASE_HASH
    assert digest(witness / "PHYSICAL_MATRIX_RECONSTRUCTION.json") == ARCHIVE_REPORT_HASH
    assert digest(witness / "PHYSICAL_CASE_AUDIT.json") == "baa53b255c90a19957946326f88f03ecc09346bbc1bfd537e72ae2b21e1fef13"
    counts = []
    inventory = []

    def save_vectors(tag, case, b0, bd, sd, axis, projection, size, drop):
        spec = case["paper_a_extension"]["full37_specification"]
        order = case["paper_a_network"]["retained_physical_buses"]
        assert order == spec["g2_bus_order"]
        r = np.array(spec["g2_r"])
        assert np.isfinite(r).all() and np.all(r > 0)
        indices = {min(island): [order.index(bus) for bus in island]
                   for island in case["paper_a_network"]["network_islands"]}
        assert len(indices) == 7
        times = [case["nw"][str(i)]["snapshot_id"] for i in range(1, 169)]
        assert len(set(times)) == len(times) == 168 and sorted(times) == times
        receipt_root = witness / "reused_points"
        comparator = read_json(receipt_root / (TAGS[tag] + "_G0") / "independent_original_dyadic.json")
        archive_report = read_json(witness / "PHYSICAL_MATRIX_RECONSTRUCTION.json")[tag]
        assert comparator["native_primal_sha256"] == archive_report["native_primal_sha256"]
        for method, directory in ANCHOR_VECTORS[tag].items():
            accepted_path = receipt_root / (TAGS[tag] + "_" + method) / "independent_original_dyadic.json"
            accepted = read_json(accepted_path)
            assert accepted["qualified"] and accepted["source_case_sha256"] == CASE_HASH
            for field in ("original_axis_sha256", "source_metric_sha256", "native_axis_count"):
                assert accepted[field] == comparator[field]
            vector = source / "GOLD_PAIR_20261126_01" / directory / "native_primal.npy"
            assert digest(vector) == accepted["native_primal_sha256"]
            x = np.load(vector, allow_pickle=False)
            # The accepted replay records the target native axis size, whereas
            # the saved vector retains the larger projected source-model axis.
            assert len(x) == size - len(drop)
            assert np.isfinite(x).all()
            assert not any(axis[k] in drop for terms in (*bd.values(), *sd.values()) for k in terms)
            b = np.broadcast_to(b0, (168, 37, 37)).copy()
            p = np.zeros((168, 37))
            for h in range(1, 169):
                for i in range(37):
                    b[h-1, i, i] += math.fsum(v * x[projection[axis[k]]] for k, v in bd[h, i].items())
                    p[h-1, i] = math.fsum(v * x[projection[axis[k]]] for k, v in sd[h, i].items())
            m = b.copy()
            m[:, range(37), range(37)] -= p
            observed = np.linalg.eigvalsh(m)[:, 0]
            expected = np.array(accepted["G0_hourly"])
            assert expected.shape == (168,)
            delta = float(np.max(np.abs(observed - expected)))
            assert delta <= 1e-8, (tag, method, delta)
            run_id = f"R3-{tag}-{method}"
            path = output / f"{run_id}_strength_hour.csv"
            states = hourly_records(run_id, times, b, p, indices, r)
            write_csv(path, states)
            counts.extend(aggregate(run_id, states))
            archive = output / f"{run_id}_physical_affine.npz"
            np.savez_compressed(archive, B=b, S_diag=p, M=m)
            inventory.append({
                "source_run_id": run_id, "source_hash": digest(accepted_path),
                "case_sha256": CASE_HASH, "availability": "REPLAYED_FROM_QUALIFIED_SAVED_VECTOR",
                "saved_hours": 168, "islands": 7, "derived_file": path.name,
                "derived_sha256": digest(path), "secondary_saved_matrix_sha256": digest(archive),
                "saved_B_max_abs_delta_pu": None, "saved_p_max_abs_delta_pu": None,
                "saved_M_max_abs_delta_pu": None,
            })
            print(run_id, "original eigmin alpha=1 max discrepancy pu", delta, flush=True)

    script = oracle.read_text(encoding="utf-8")
    marker = "        x=np.load(folder/'native_primal.npy');assert len(x)==n-len(drop)\n"
    assert script.count(marker) == 1
    script = script.replace(marker,
        "        save_vectors(tag,d,B0,Bd,Sd,axis,projection,n,drop)\n        continue\n" + marker)
    loop = "    try:\n        src="
    assert script.count(loop) == 1
    script = script.replace(loop, "    if tag=='QCRM':continue\n" + loop)
    # The historical script catches exceptions for all three tags and writes
    # receipts into its input root. This adapter fails immediately and does not
    # execute an archive write or the archived G0 state output branch.
    script = script[:script.index("    except Exception as e:")] + "    except Exception:\n        raise\n"
    original_args = sys.argv
    try:
        sys.argv = [str(oracle), str(witness)]
        exec(compile(script, str(oracle), "exec"), {"save_vectors": save_vectors})
    finally:
        sys.argv = original_args
    assert len(inventory) == 4
    write_csv(output / "S0_ORIGINAL_AFFINE_CROSS_FEASIBILITY.csv", counts)
    write_csv(output / "S0_ORIGINAL_AFFINE_INVENTORY.csv", inventory)


if __name__ == "__main__":
    csv.field_size_limit(2**30)
    root, output = map(Path, sys.argv[1:3])
    if len(sys.argv) == 4 and sys.argv[3] == "--additional":
        extract_additional(root, output)
    else:
        extract(root, output)

