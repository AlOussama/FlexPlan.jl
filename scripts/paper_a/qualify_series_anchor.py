"""Read frozen D24 and derive the no-optimize island-anchor certificate.

The E: certificate contains original bus coordinates and stays in local custody.
Only its digest and cleared island aggregates belong in the public handoff.
"""

import hashlib
import json
import math
import sys
from fractions import Fraction
from pathlib import Path


def outward(value, direction):
    rounded = float(value)
    target = math.inf if direction == "up" else -math.inf
    if (direction == "up" and Fraction(rounded) < value) or (
        direction == "down" and Fraction(rounded) > value
    ):
        rounded = math.nextafter(rounded, target)
    return rounded


def digest(value):
    return hashlib.sha256(json.dumps(value, separators=(",", ":")).encode()).hexdigest()


def qualified_block(table, source, beta):
    role = source.get("paper_a_full37_online", {}).get("mode", "SYN_ORDINARY")
    clazz = source["source_class"]
    status = source["gen_status" if table == "gen" else "status"]
    count = source["nmax"] * source["a_conn"]
    capable = (
        status == 1 and count >= 1 and source["source_equivalent_valid"] is True
        and not source["fixed_strength_already_in_network"] and beta > 0
        and (source["nmax"] == source["n0"] or source["cost_inv_per_mw"] > 0)
        and source["a_res"] > 0 and source["p_max_pu"] > 0
    )
    lower = source.get("p_min_pu", 0.0)
    if clazz == "SYN":
        capable &= source["source_parameter_study_valid"] is True
        if role in {"SELECTIVE_SYN", "PHS_SYN"}:
            lower = source["paper_a_full37_online"]["strength_minimum_pu"]
        if role == "PHS_SYN":
            discharge = lower * source["p_block_max"]
            efficiency = source["discharge_efficiency"]
            energy_upper = count * source["e_block"] * efficiency + (
                max(0, count - 1) * source["charge_rating"] * source["charge_efficiency"] * efficiency
            )
            capable &= energy_upper >= discharge
    else:
        capable &= (
            clazz == "GFM" and role == "GFM_FROZEN_E_PROXY"
            and source["source_model_scope"] == "frozen_E_planning_proxy"
        )
    return bool(capable and source["p_max_pu"] >= lower), role, lower


def source_inventory(raw, components):
    groups = {node: k for k, nodes in enumerate(components) for node in nodes}
    delta = [math.inf] * len(components)
    min_headroom = [math.inf] * len(components)
    max_source = [Fraction(0)] * len(components)
    records = []
    for hour, network in sorted(raw["nw"].items(), key=lambda pair: int(pair[0])):
        maxima = {node: Fraction(0) for node in groups}
        available = [[] for _ in components]
        capped = [Fraction(0)] * len(components)
        for table in ("gen", "storage", "ne_storage"):
            for key, source in sorted(network.get(table, {}).items(), key=lambda pair: int(pair[0])):
                if source.get("source_class") not in {"SYN", "GFM"}:
                    continue
                beta = source["mu_str"] * source["b_block"]
                assert math.isfinite(beta) and beta >= 0
                region = source["region_id"]
                k = groups[region]
                bound = Fraction(beta) * source["nmax"]
                maxima[region] += bound
                eligible, role, lower = qualified_block(table, source, beta)
                if eligible:
                    available[k].append(beta)
                    capped[k] += bound * Fraction(source["a_conn"])
                records.append((int(hour), k + 1, table, int(key), role, source["n0"], source["nmax"],
                                lower, source["p_max_pu"], beta, eligible))
        for k, nodes in enumerate(components):
            if not available[k]:
                raise ValueError(f"No qualified credit increment in island {k + 1}, hour {hour}")
            delta[k] = min(delta[k], min(available[k]))
            min_headroom[k] = min(min_headroom[k], capped[k])
            max_source[k] = max(max_source[k], *(maxima[node] for node in nodes))
    return delta, min_headroom, max_source, records


def edge_bounds(raw):
    network = raw["paper_a_network"]
    assert not network["eliminated_physical_buses"] and not network["fixed_sources_in_network"]
    pos = {node: i for i, node in enumerate(network["retained_physical_buses"])}
    reference = network["B0_reference_pu"]
    edges = []
    weighted_degrees = {node: Fraction(0) for node in pos}
    for row in network["branch_primitives"]:
        if row["status"] == 0:
            continue
        assert row["status"] == 1 and row["source_component"] == "lines"
        assert row.get("tap_ratio", 1) == 1 and row.get("phase_shift", 0) == 0
        a, b = row["bus0"], row["bus1"]
        r, x = Fraction(row["r_phys"]), Fraction(row["x_phys"])
        exact = Fraction(row["z_base"]) * x / (r * r + x * x)
        stored = Fraction(abs(reference[pos[a]][pos[b]]))
        assert exact > 0 and stored > 0 and a != b
        # Reserve a representational margin, then require the actual built edge >= this bound.
        lower = outward(min(exact, stored) - Fraction(1, 10**12), "down")
        if lower <= 0:
            raise ValueError("Series coefficient margin consumes a physical edge")
        edges.append((a, b, lower))
        for node in (a, b):
            weighted_degrees[node] += max(exact, stored) + Fraction(1, 10**12)
    assert len(edges) == len({frozenset((a, b)) for a, b, _ in edges}) == 52
    return edges, weighted_degrees


def path_bound(component, edges, delta):
    distances = {(a, a): Fraction(0) for a in component}
    for a, b, lower in edges:
        if a in component and b in component:
            distances[a, b] = distances[b, a] = 1 / Fraction(lower)
    for k in component:
        for a in component:
            for b in component:
                if (a, k) in distances and (k, b) in distances:
                    candidate = distances[a, k] + distances[k, b]
                    distances[a, b] = min(candidate, distances.get((a, b), candidate))
    denominator = len(component) / Fraction(delta) + max(
        sum(distances[a, b] for b in component) for a in component
    )
    return 1 / denominator


def main(case, output):
    path = Path(output).resolve()
    if path.drive.upper() != "E:":
        raise ValueError("Local anchor certificate must be on E:")
    content = Path(case).read_bytes()
    sha = hashlib.sha256(content).hexdigest()
    if sha != "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3":
        raise ValueError("Unqualified D24 bytes")
    raw = json.loads(content)
    components = raw["paper_a_network"]["network_islands"]
    assert list(map(len, components)) == [25, 4, 3, 1, 1, 2, 1] and len(raw["nw"]) == 24
    thresholds, capacity, max_source, inventory = source_inventory(raw, components)
    thresholds_sha = digest(thresholds)
    if thresholds_sha != "463439733b58a925a04e02d32b38f7beec0287a0496254c42f9860d855f5e0e7":
        raise ValueError(f"Computed thresholds differ from independent acceptance: {thresholds}")
    assert all(cap >= Fraction(delta) for cap, delta in zip(capacity, thresholds))
    edges, degrees = edge_bounds(raw)
    roundoff = Fraction.from_float(1e-10)
    spectral = [path_bound(c, edges, d) - roundoff for c, d in zip(components, thresholds)]
    assert min(spectral) > 0
    scale = [2 * max(degrees[n] for n in c) + roundoff + upper for c, upper in zip(components, max_source)]
    inverse = [1 / val for val in spectral]
    signed_update = [max(Fraction(d), upper) for d, upper in zip(thresholds, max_source)]
    woodbury = [size + size * size * cap for size, cap in zip(signed_update, inverse)]
    summary = dict(
        case_sha256=sha, operator="SERIES_V1", policy="SERIES_ANCHOR", units="pu_100MVA",
        components=components, path_edges=edges, delta=thresholds, delta_sha256=thresholds_sha,
        source_inventory_sha256=digest(inventory), independent_parameter_reviewer="/root/s2_parameter_review",
        original_max_source_coordinate_pu=[outward(x, "up") for x in max_source],
        necessary_min_capacity_pu=[outward(x, "down") for x in capacity],
        roundoff_margin_pu=float(roundoff), lambda_lb_pu=[outward(x, "down") for x in spectral],
        inverse_caps=[outward(x, "up") for x in inverse],
        condition_upper=[outward(x / lo, "up") for x, lo in zip(scale, spectral)],
        woodbury_H_upper=[outward(x, "up") for x in inverse],
        woodbury_D_upper=[outward(x, "up") for x in signed_update],
        woodbury_W_upper=[outward(x, "up") for x in woodbury],
        woodbury_DW_upper=[outward(d * w, "up") for d, w in zip(signed_update, woodbury)],
        optimizer_calls=0, joint_feasibility="UNKNOWN",
    )
    with path.open("x", encoding="utf-8", newline="\n") as file:
        json.dump(summary, file, indent=2)
        file.write("\n")
    print(json.dumps({key: value for key, value in summary.items() if key not in {"components", "path_edges"}}))


if __name__ == "__main__":
    main(*sys.argv[1:])
