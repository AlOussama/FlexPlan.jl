"""Derive same-state S0 diagnostics from the hash-bound archived original replay.

The archived independent oracle reconstructs physical stamps and input/point
coordinates. A single observer inserted at its B/M construction emits further
diagnostics and leaves that oracle's accepted files and checks unchanged.
"""
import csv
import hashlib
import itertools
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np

ORACLE_HASH = "715d446675b3f838f1bec455e16e2ff1c25d3bc3383951c9a9b7f072364abe9e"
MARKER = "  B=B0+np.diag(b);M=B-np.diag(p)\n"
METHODS = ("LOCAL", "G0", "G1", "G2")
PATTERNS = tuple(itertools.product((False, True), repeat=2))
SPECTRAL_TOL = 1e-8
ROW_TOL = 1e-7
M2_ID = "SGOV145-WK08-70-M2-LP"
M2_INPUTS = {
    "CASES/M2/case.json": "9a3ade9dda737d39f7bea9b100463ee3b3b7606b671eaaca4e553c79ad63e02b",
    "M2/relaxed/full_primal.csv": "6f45ea5f2b87bd0701baf4415d85ef1611be73b92fc0208cb8d52367368ac8e7",
    "M2/relaxed/variable_coordinates.csv": "4b20ac84fa503c54f257c771e88ff65aab998d566ab9ebb80376d51abf7fc34f",
    "M2/relaxed/live_profile.json": "f3062d468ec7b102542f16db2f80b08634d3440705799559e6f1eed7767eb12a",
    "M2_REGISTER.json": "345e88b5e298dd7bed84197524bd0e45ccdc99a39dff2d43723efa986678093b",
    "QA_R/M2_P5.json": "bfbbed5575b5c34077ae29307715838d3f1ff5702ec7bead0443628443a4825d",
}


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def write_csv(path, records):
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, records[0].keys())
        writer.writeheader()
        writer.writerows(records)


def spectral_status(matrix):
    eigenvalues = np.linalg.eigvalsh(matrix)
    minimum = eigenvalues[0]
    return minimum >= -SPECTRAL_TOL * max(1., np.max(np.abs(eigenvalues))), float(minimum)


def normalized_gamma(b, p):
    active = p > 0
    if not np.any(active):
        return None, "ZERO_EXPOSURE"
    if not np.all(active):
        eigenvalues, vectors = np.linalg.eigh(b[np.ix_(~active, ~active)])
        scale = max(1., np.max(np.abs(eigenvalues)))
        tol = SPECTRAL_TOL * scale
        if eigenvalues[0] < -tol:
            return None, "COMPLEMENT_NOT_PSD"
        coupling = vectors.T @ b[np.ix_(~active, active)]
        # The archived topology can give exact zero blocks. A small but
        # nonzero complement eigenvalue can change Schur rank; disclose it.
        if np.any((np.abs(eigenvalues) > 0) & (np.abs(eigenvalues) <= tol)):
            return None, "COMPLEMENT_RANK_UNRESOLVED"
        positive = eigenvalues > tol
        if np.any(np.abs(coupling[~positive, :]) > tol):
            return None, "COMPLEMENT_RANGE_FAILED"
        weighted = coupling[positive, :] / np.sqrt(eigenvalues[positive, None])
        reduced = b[np.ix_(active, active)] - weighted.T @ weighted
    else:
        reduced = b
    exposure_sqrt = np.sqrt(p[active])
    gamma = np.linalg.eigvalsh(reduced / np.outer(exposure_sqrt, exposure_sqrt))[0]
    return float(gamma), "DEFINED"


def scaled_row(b, p, alpha, weight):
    lhs = b @ weight
    rhs = alpha * p * weight
    scaled_margin = (lhs - rhs) / np.maximum(1., np.maximum(np.abs(lhs), np.abs(rhs)))
    return bool(np.min(scaled_margin) >= -ROW_TOL), float(np.min(scaled_margin))


def evaluate(b, p, r, alpha):
    if not np.array_equal(b, b.T) or not np.isfinite(b).all() or not np.isfinite(p).all():
        raise ValueError("Invalid original-coordinate affine state")
    m = b - np.diag(alpha * p)
    global_pass, lambda_min = spectral_status(m)
    _, b_min = spectral_status(b)
    if np.any(p < 0):
        return dict.fromkeys(METHODS), b_min, lambda_min, None, "NEGATIVE_EXPOSURE", None
    local_pass = True
    for i, exposure in enumerate(p):
        local = b.copy()
        local[i, i] -= alpha * exposure
        passed, _ = spectral_status(local)
        local_pass &= bool(passed)
    g1 = g2 = None
    if np.max(b - np.diag(b.diagonal())) <= 0:
        g1, _ = scaled_row(b, p, alpha, np.ones(len(p)))
        if np.isfinite(r).all() and np.all(r > 0):
            g2, _ = scaled_row(b, p, alpha, r)
    gamma, status = normalized_gamma(b, p)
    local_ratio = None
    if b_min > SPECTRAL_TOL * max(1., np.linalg.norm(b, 2)) and np.any(p > 0):
        inverse_diag = np.diag(np.linalg.solve(b, np.eye(len(p))))
        active = p > 0
        local_ratio = float(np.min(1. / (p[active] * inverse_diag[active])))
    return dict(zip(METHODS, (local_pass, bool(global_pass), g1, g2))), b_min, lambda_min, gamma, status, local_ratio


def aggregate(run_id, hours):
    by_scope = defaultdict(list)
    for state in hours:
        by_scope[state["alpha"], state["scope_key"]].append(state)
    results = []
    for (alpha, scope), states in sorted(by_scope.items()):
        for first, second in itertools.combinations(METHODS, 2):
            patterns = Counter((s[first], s[second]) for s in states
                               if s[first] is not None and s[second] is not None)
            count = sum(patterns.values())
            for pattern in PATTERNS:
                results.append({
                    "source_run_id": run_id, "alpha": alpha, "scope_key": scope,
                    "method_first": first, "method_second": second,
                    "first_pass": pattern[0], "second_pass": pattern[1],
                    "count": patterns[pattern], "joint_eligible_states": count,
                    "total_saved_states": len(states),
                })
    return results


def run_all(archive, intake, output, requested):
    oracle = archive / "02_replay_case.py"
    assert digest(oracle) == ORACLE_HASH
    source = oracle.read_text(encoding="utf-8")
    assert source.count(MARKER) == 1
    source = source.replace(MARKER, MARKER + "  observer(d, t, B0, B, p, M)\n")
    code = compile(source, str(oracle), "exec")
    profile_condition = "old=method!='G2'"
    assert source.count(profile_condition) == 1
    # M2 has the same modern profile layout but was not a registered gold row.
    m2_code = compile(source.replace(profile_condition, "old=method not in ('G2','M2')"),
                      str(oracle), "exec")
    bindings = rows(intake / "matrix_archived_replay_bindings.csv")
    identities = rows(intake / "IDENTITY_KW08_ARCHIVED_RUNS.csv")
    if M2_ID in requested:
        bindings.append({
            "row_id": M2_ID, "case_sha256": M2_INPUTS["CASES/M2/case.json"],
            "archived_replay_sha256": M2_INPUTS["QA_R/M2_P5.json"],
        })
    all_counts = []
    inventory = []
    output.mkdir(parents=True, exist_ok=True)
    for binding in bindings:
        run_id = binding["row_id"]
        if requested and run_id not in requested:
            continue
        if run_id == M2_ID:
            m2_root = archive.parent / "SGOV145_20261121_01"
            for path, sha in M2_INPUTS.items():
                assert digest(m2_root / path) == sha, path
            replay = json.loads((m2_root / "QA_R/M2_P5.json").read_bytes())
            assert replay["status"] == "RELAXATION_ACCEPTED"
            case = m2_root / "CASES/M2/case.json"
            run_folder = m2_root / "M2/relaxed"
        else:
            replay_path = archive / binding["archived_replay_relative_path"]
            assert digest(replay_path) == binding["archived_replay_sha256"]
            replay = json.loads(replay_path.read_bytes())
            archived_sources = {Path(k): v for k, v in replay["source_hashes"].items()}
            identity_rows = [row for row in identities if row["row_id"] == run_id]
            assert identity_rows and all(row["verification_status"] == "HASH_MATCH" for row in identity_rows)
            matching = [path for path, sha in archived_sources.items()
                        if sha == binding["case_sha256"]]
            assert len(matching) == 1
            case = matching[0]
            run_folder = Path(replay["folder"])
        archive_state = run_folder / "strength_reconstruction.json"
        saved = None
        state_hash = None
        delta = dict.fromkeys(("B", "p", "M"))
        if archive_state.is_file():
            state_hash = digest(archive_state)
            saved = json.loads(archive_state.read_bytes())
            assert len(saved) == 168
            delta = dict.fromkeys(delta, 0.0)
        states = []

        def observer(data, time_id, b0, b, p, m):
            net = data["paper_a_network"]
            order = {name: i for i, name in enumerate(net["retained_physical_buses"])}
            assert np.max(np.abs(b0 - np.asarray(net["B0_reference_pu"]))) <= 1e-10
            assert np.array_equal(m, b - np.diag(p))
            if saved is not None:
                actual = saved[str(time_id)]["reconstruction"]
                assert actual["regions"] == list(order) and actual["alpha"] == 1
                for field, value in (("B", b), ("p", p), ("M", m)):
                    error = float(np.max(np.abs(value - np.asarray(actual[field]))))
                    assert error <= 1e-9, (run_id, time_id, field, error)
                    delta[field] = max(delta[field], error)
            spec = data["paper_a_extension"]["full37_specification"]
            assert list(order) == spec["g2_bus_order"]
            r = np.array(spec["g2_r"])
            time = data["nw"][str(time_id)]["snapshot_id"]
            for alpha in (1, 2, 3):
                hourly = []
                for island in net["network_islands"]:
                    index = [order[bus] for bus in island]
                    scope = "island-hour:" + min(island)
                    values = evaluate(b[np.ix_(index, index)], p[index], r[index], alpha)
                    statuses, b_min, eig, gamma, gamma_status, ratio = values
                    record = {
                        "source_run_id": run_id, "timestamp": time, "alpha": alpha,
                        "scope_key": scope, **statuses, "eigmin_B_pu": b_min,
                        "eigmin_M_pu": eig, "gamma": gamma, "gamma_status": gamma_status,
                        "gamma_minus_alpha": None if gamma is None else gamma - alpha,
                        "min_LOCAL_ratio": ratio,
                    }
                    states.append(record)
                    hourly.append(record)
                scoped = {method: all(s[method] for s in hourly)
                          if all(s[method] is not None for s in hourly) else None
                          for method in METHODS}
                gamma_values = [s["gamma"] for s in hourly if s["gamma"] is not None]
                undefined = {s["gamma_status"] for s in hourly} - {"DEFINED", "ZERO_EXPOSURE"}
                gamma = min(gamma_values) if gamma_values and not undefined else None
                ratios = [s["min_LOCAL_ratio"] for s in hourly if s["min_LOCAL_ratio"] is not None]
                states.append({
                    "source_run_id": run_id, "timestamp": time, "alpha": alpha,
                    "scope_key": "system-hour", **scoped,
                    "eigmin_B_pu": min(s["eigmin_B_pu"] for s in hourly),
                    "eigmin_M_pu": min(s["eigmin_M_pu"] for s in hourly),
                    "gamma": gamma, "gamma_status": "|".join(sorted(undefined))
                    if undefined else "DEFINED" if gamma is not None else "ZERO_EXPOSURE",
                    "gamma_minus_alpha": None if gamma is None else gamma - alpha,
                    "min_LOCAL_ratio": min(ratios) if ratios else None,
                })

        scope = {"__file__": str(oracle), "observer": observer}
        exec(m2_code if run_id == M2_ID else code, scope)
        if run_id == M2_ID:
            oracle_read = scope["read"]
            def read_with_m2_profile(path):
                if path == run_folder / "profile.json":
                    return oracle_read(run_folder / "live_profile.json")
                return oracle_read(path)
            scope.update(root=m2_root, read=read_with_m2_profile)
        result = scope["run"](run_folder, case, replay["method"], replay["mode"])
        if run_id == M2_ID:
            assert result["counts"] == replay["physical_checks"]
        else:
            assert result["source_hashes"] == replay["source_hashes"]
            assert replay["failed"] == []
        assert result["failed"] == []
        assert len(states) == 168 * 8 * 3
        all_counts.extend(aggregate(run_id, states))
        state_file = output / f"{run_id}_strength_hour.csv"
        write_csv(state_file, states)
        inventory.append({
            "source_run_id": run_id, "source_hash": binding["archived_replay_sha256"],
            "case_sha256": binding["case_sha256"], "availability": "RECONSTRUCTED",
            "saved_hours": 168, "islands": 7, "derived_file": state_file.name,
            "derived_sha256": digest(state_file),
            "secondary_saved_matrix_sha256": state_hash,
            "saved_B_max_abs_delta_pu": delta["B"],
            "saved_p_max_abs_delta_pu": delta["p"],
            "saved_M_max_abs_delta_pu": delta["M"],
        })
    if requested:
        assert set(requested) == {row["source_run_id"] for row in inventory}
    write_csv(output / "S0_ORIGINAL_AFFINE_CROSS_FEASIBILITY.csv", all_counts)
    write_csv(output / "S0_ORIGINAL_AFFINE_INVENTORY.csv", inventory)


if __name__ == "__main__":
    archive, intake, output = map(Path, sys.argv[1:4])
    run_all(archive, intake, output, sys.argv[4:])
