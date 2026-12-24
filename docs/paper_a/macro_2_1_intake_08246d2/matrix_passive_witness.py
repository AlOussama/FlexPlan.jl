"""Reconstruct archived Full37 passive Y/B0 without invoking the producer or solver."""
import hashlib
import json
import sys
from pathlib import Path

import numpy as np


def audit(case_file):
    file_bytes = case_file.read_bytes()
    data = json.loads(file_bytes)
    network = data["paper_a_network"]
    order = network["physical_ac_bus_order"]
    ids = {bus: i for i, bus in enumerate(order)}
    assert len(ids) == len(order)
    assert network["eliminated_physical_buses"] == []
    assert network["retained_physical_buses"] == order
    assert not network["fixed_sources_in_network"]
    series = np.zeros((len(order), len(order)), dtype=complex)
    shunt = np.zeros(len(order), dtype=complex)
    neighbors = {bus: set() for bus in order}
    active_branches = 0
    for branch in network["branch_primitives"]:
        if branch["status"] == 0:
            continue
        a, b = branch["bus0"], branch["bus1"]
        i, j = ids[a], ids[b]
        assert branch.get("tap_ratio", 1) == 1
        assert branch.get("phase_shift", 0) == 0
        assert not branch.get("unsupported_physical_model", False)
        assert branch["r_pu"] >= 0 and branch["x_pu"] > 0
        y = 1 / complex(branch["r_pu"], branch["x_pu"])
        series[np.ix_([i, j], [i, j])] += y * np.array([[1, -1], [-1, 1]])
        shunt[[i, j]] += 0.5j * branch["b_pu"]
        neighbors[a].add(b)
        neighbors[b].add(a)
        active_branches += 1

    for bus, stamp in network["fixed_shunts"].items():
        shunt[ids[bus]] += complex(stamp.get("gs_pu", 0), stamp.get("bs_pu", 0))

    islands = []
    remaining = set(order)
    while remaining:
        pending = [min(remaining)]
        members = set()
        while pending:
            bus = pending.pop()
            if bus not in members:
                members.add(bus)
                pending.extend(neighbors[bus] - members)
        islands.append(tuple(sorted(members)))
        remaining -= members
    assert sorted(islands) == sorted(tuple(sorted(c)) for c in network["network_islands"])

    y = series + np.diag(shunt)
    b0 = -y.imag
    tol = 1e-10
    expected_y = np.asarray(network["Y_positive_real_pu"]) + 1j * np.asarray(
        network["Y_positive_imag_pu"]
    )
    y_error = float(np.max(np.abs(y - expected_y)))
    b_error = float(np.max(np.abs(b0 - network["B0_reference_pu"])))
    assert y_error <= tol and b_error <= tol
    assert np.array_equal(b0, b0.T)
    assert np.max(b0 - np.diag(b0.diagonal())) <= 0
    dc_counts = set()
    refs = set(network["reference_buses"])
    for snap in data["nw"].values():
        dc_counts.add(sum(link["br_status"] != 0 for link in snap["dcline"].values()))
        assert snap["baseMVA"] == data["baseMVA"]
        assert refs == {v["name"] for v in snap["bus"].values() if v["bus_type"] == 3}
    assert all(len(set(island) & refs) == 1 for island in islands)

    spectra = []
    for island in islands:
        index = [ids[bus] for bus in island]
        cross_section = np.ix_(index, index)
        margin, modes = np.linalg.eigh(b0[cross_section])
        mode = modes[:, 0]
        spectra.append({
            "island_first_bus": island[0],
            "bus_count": len(island),
            "minimum_B0_eigenvalue_pu": float(margin[0]),
            "series_quadratic_form_at_critical_mode_pu": float(
                mode @ (-series.imag[cross_section]) @ mode
            ),
            "shunt_quadratic_form_at_critical_mode_pu": float(
                mode @ (-shunt.imag[index] * mode)
            ),
        })
    return {
        "classification": "ARCHIVED_PASSIVE_B0_RECONSTRUCTION_FROM_EXPORTED_PRIMITIVES",
        "case_path": str(case_file),
        "case_sha256": hashlib.sha256(file_bytes).hexdigest(),
        "baseMVA": data["baseMVA"],
        "snapshots": len(data["nw"]),
        "active_ac_branches": active_branches,
        "active_dc_link_counts": sorted(dc_counts),
        "retained_buses": len(order),
        "ac_islands": len(islands),
        "max_abs_y_difference": y_error,
        "max_abs_B0_difference": b_error,
        "case_passive_domain_issues": network["passive_domain_issues"],
        "per_island": spectra,
        "source_and_state_scope": "B0 only. Actual source plant parameters and B/S/M state, cost and UC evidence are outside this receipt.",
    }


if __name__ == "__main__":
    print(json.dumps(audit(Path(sys.argv[1])), indent=2, allow_nan=False))
