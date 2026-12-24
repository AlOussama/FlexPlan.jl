"""Read existing D24 run evidence and create an immutable snapshot without solving."""
import argparse
import csv
import hashlib
import json
from pathlib import Path


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read(path):
    return json.loads(path.read_bytes()) if path.is_file() else {}


def table(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def write(path, rows, defaults=()):
    fields = list(dict.fromkeys((*defaults, *(key for row in rows for key in row))))
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("intake", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    root, intake, out = args.root.resolve(), args.intake.resolve(), args.output.resolve()
    gate_files = {sha(path): path for path in root.glob("IMPLEMENTATION_FREEZE_MANIFEST*.json")}
    gates = {digest: read(path) for digest, path in gate_files.items()}
    active_gate = list(sorted(gate_files.values()))[-1]
    gate = read(active_gate)
    rows = table(intake / "RUN_REUSE_AND_DELTA_MATRIX.csv")
    positions = {row["planned_position_id"] for row in rows}
    if len(rows) != 52 or len(positions) != 52:
        raise ValueError("Expected 52 unique registered positions")
    unexpected = {path.name for path in (root / "attempts").iterdir() if path.is_dir()} - positions
    if unexpected:
        raise ValueError(f"Unregistered attempt directories: {sorted(unexpected)}")
    attempts, points, artifacts, case_rows, footprint = [], [], [], [], []
    linked = {}

    def artifact(path, family, position="", custody="OBSERVED"):
        if path.is_file():
            item = dict(position=position, family=family, path=str(path), sha256=sha(path), custody=custody)
            artifacts.append(item)
            return item["sha256"]
        return ""

    for digest, path in gate_files.items():
        artifact(path, "freeze")
    for path in (root / "D24_PUBLICATION_INPUTS_01").glob("*.csv"):
        artifact(path, path.stem, custody="PREPARED_INPUT_NOT_PRODUCTION_RESULT")
    for relative in ("matrix_s0_manifest.csv", "pq_s0/matrix_s0_manifest.csv",
                     "S5_R3_SOURCE_BINDINGS.csv", "matrix_archived_replay_bindings.csv"):
        artifact(intake / relative, Path(relative).stem, custody="HISTORICAL_EVIDENCE_SCOPE_ONLY")
    checked_cross_files = set()
    for relative in ("matrix_s0_manifest.csv", "pq_s0/matrix_s0_manifest.csv"):
        for source in table(intake / relative):
            pos = source["source_run_id"]
            if artifact(Path(source["actual_path"]), "strength_hour", pos,
                        "HISTORICAL_EVIDENCE_SCOPE_ONLY") != source["derived_sha256"]:
                raise ValueError(f"{pos}: archived strength-hour source differs")
            cross_file = Path(source["cross_feasibility_path"])
            if cross_file not in checked_cross_files:
                if artifact(cross_file, "cross_feasibility",
                            custody="HISTORICAL_EVIDENCE_SCOPE_ONLY") != source["cross_feasibility_sha256"]:
                    raise ValueError(f"{cross_file}: historical cross-feasibility source differs")
                checked_cross_files.add(cross_file)
    for source in table(intake / "S5_R3_SOURCE_BINDINGS.csv"):
        path = Path(source["path"])
        if artifact(path, f"R3/{path.stem}", custody=source["scope"]) != source["sha256"]:
            raise ValueError(f"{path}: archived S5 evidence differs")
    recovered = {}
    for path in sorted(root.glob("P*_EXPORT_RECOVERY_*/recovery_receipt.json")):
        receipt = read(path)
        pos = receipt["position"]
        source = root / "attempts" / pos / "full_primal.csv"
        spec = source.parent / "position_spec.json"
        source_attempt = read(source.parent / "attempt.json")
        if (
            not source.is_file() or sha(source) != receipt["source_point_sha256"]
            or not spec.is_file() or sha(spec) != receipt["source_spec_sha256"]
            or receipt["freeze_sha256"] != source_attempt.get("freeze_sha256")
            or receipt["native_model_content_sha256"] != source_attempt.get("native_model_content_sha256")
        ):
            raise ValueError(f"{path}: recovery source point cannot be bound")
        if receipt["optimizer_called"] is not False:
            raise ValueError(f"{path}: unexpected optimizer call")
        artifact(path, "no_solve_recovery", pos, "HASH_BOUND_RECOVERY")
        exports = recovered.setdefault(pos, {})
        for name, digest in receipt["exports_sha256"].items():
            exported = path.parent / name
            if sha(exported) != digest:
                raise ValueError(f"{exported}: recorded export digest differs")
            artifact(exported, exported.stem, pos, "HASH_BOUND_RECOVERY")
            exports[exported.stem] = str(exported)

    for prior in rows:
        pos = prior["planned_position_id"]
        folder = root / "attempts" / pos
        cell = gate["cells"].get(pos, {})
        disposition = cell.get("disposition", prior["disposition"])
        if pos == "WK08-70-G0-MILP-NEW":
            disposition = gate["S4_disposition"]
        scope_reused = disposition.startswith("REUSE")
        attempt_path = folder / "attempt.json"
        attempt = read(attempt_path)
        if not attempt:
            status = "NOT_EXECUTED" if disposition == "READY_VERIFIED" else disposition
            linked[pos] = dict(prior, freeze_disposition=disposition, run_status=status,
                               actual_attempts=0, historical_scope_reuse=scope_reused)
            continue
        if attempt["position"] != pos or attempt["freeze_sha256"] not in gates:
            raise ValueError(f"{pos}: attempt does not bind a known freeze")
        frozen = gates[attempt["freeze_sha256"]]["cells"][pos]
        if attempt["native_model_content_sha256"] != frozen["native_model_content_sha256"]:
            raise ValueError(f"{pos}: model content differs from frozen model")
        actual_gate = gates[attempt["freeze_sha256"]]
        case_rows.append(dict(position=pos, freeze_sha256=attempt["freeze_sha256"],
                              case_sha256=frozen["source_case_sha256"],
                              profile_sha256=frozen["profile_sha256"],
                              scenario_delta_sha256=frozen["scenario_delta_sha256"],
                              consumer_commit=actual_gate["consumer_commit"],
                              producer_commit=actual_gate["producer_commit"],
                              julia_version=actual_gate["julia_version"],
                              julia_executable_sha256=actual_gate["julia_executable_sha256"],
                              native_model_content_sha256=attempt["native_model_content_sha256"]))
        native_receipt = Path(frozen["native_receipt_path"])
        if sha(native_receipt) != frozen["native_receipt_sha256"]:
            raise ValueError(f"{pos}: native qualification receipt digest differs")
        native_record = read(native_receipt)
        artifact(native_receipt, "native_binding", pos)
        footprint.append(dict(position=pos, backend=frozen["backend"],
                              solver_version=frozen["solver_version"],
                              solver_library_sha256=frozen["solver_library_sha256"],
                              mapped_original_variables=native_record["mapped_original_variables"],
                              mapped_scalar_rows=native_record["mapped_scalar_rows"],
                              native_cones=native_record.get("native_cones", ""),
                              native_receipt_sha256=frozen["native_receipt_sha256"],
                              effective_solver_settings=json.dumps(
                                  attempt["effective_solver_settings"], sort_keys=True)))
        finish = read(folder / "termination.json")
        bound = read(folder / "bound_point.json")
        if bound and bound["target_id"] != pos:
            raise ValueError(f"{pos}: point/bound targets a different cell")
        status = finish.get("termination_status", "RESERVED_NO_TERMINATION")
        for name in ("attempt.json", "position_spec.json", "termination.json", "bound_point.json"):
            artifact(folder / name, Path(name).stem, pos)
        independent = {}
        for path in sorted((root / "INDEPENDENT_POINT_AUDIT").glob(f"{pos}*.json")):
            purpose = path.stem.removeprefix(pos + "_")
            independent[purpose] = read(path)
            artifact(path, "independent_audit_output", pos)
        replay = root / "INDEPENDENT_POINT_AUDIT" / (pos + "_ORIGINAL_REPLAY") / "replay_receipt.json"
        review = read(replay)
        point_hash = artifact(folder / "full_primal.csv", "full_primal", pos)
        if review and (review["optimizer_called"] is not False or review["point_sha256"] != point_hash):
            raise ValueError(f"{pos}: original replay is not bound to the saved point")
        proof = artifact(replay, "original_row_replay", pos)
        if proof:
            residual = replay.parent / "original_row_residuals.csv"
            if sha(residual) != review["residual_sha256"]:
                raise ValueError(f"{pos}: original row residual digest differs")
            artifact(residual, "original_row_residuals", pos)
        for path in folder.glob("*.csv"):
            if path.name != "full_primal.csv":
                artifact(path, path.stem, pos, "DIRECT_EXPORT_PRESENT_NOT_QUALIFIED")
        for name in ("physical_point.json", "export_receipt.json"):
            artifact(folder / name, Path(name).stem, pos, "DIRECT_EXPORT_PRESENT_NOT_QUALIFIED")
        attempts.append(dict(position=pos, freeze_sha256=attempt["freeze_sha256"],
                             attempt_sha256=sha(attempt_path), seconds_limit=attempt["seconds_limit"],
                             elapsed_solver_seconds=finish.get("elapsed_s", ""), termination_status=status,
                             primal_status=finish.get("primal_status", ""), dual_status=finish.get("dual_status", ""),
                             native_model_content_sha256=attempt["native_model_content_sha256"]))
        if bound:
            physical = independent.get("ORIGINAL_PHYSICAL_COST", {})
            native_point = independent.get("NATIVE_POINT", {})
            physical_hashes = {a["sha256"] for a in artifacts
                               if a["position"] == pos and a["family"] == "physical_point"}
            if physical and physical["point_hash"] not in (physical_hashes | {point_hash}):
                raise ValueError(f"{pos}: independent physical cost is not bound to the saved point")
            if native_point and native_point["point_sha256"] != point_hash:
                raise ValueError(f"{pos}: native point audit is not bound to the saved point")
            points.append(dict(position=pos, point_sha256=point_hash, original_row_replay_sha256=proof,
                               row_replay_status=review.get("status", ""),
                               original_objective=review.get("original_objective", ""),
                               independently_reconstructed_cost_EUR2025=physical.get(
                                   "independent_cost_EUR2025", ""),
                               native_original_scaled_residual=native_point.get(
                                   "maximum_scaled_residual", ""),
                               **bound))
        linked[pos] = dict(prior, actual_case_sha256=frozen["source_case_sha256"],
                           freeze_disposition=disposition, run_status=status, actual_attempts=1,
                           historical_scope_reuse=False,
                           solver_evidence_status=finish.get("solver_evidence_status", ""),
                           independent_row_replay_status=review.get("status", ""))

    publication = []
    for entry in table(intake / "PUBLICATION_SOURCE_STATUS.csv"):
        requested = [pos for pos in entry["registered_position_ids"].split(";") if pos in linked]
        relevant = [a for a in artifacts if a["position"] in requested]
        if any(pos.startswith("D24-") for pos in requested):
            relevant += [a for a in artifacts if a["custody"] == "PREPARED_INPUT_NOT_PRODUCTION_RESULT"]
        if any(linked[pos]["historical_scope_reuse"] for pos in requested):
            relevant += [a for a in artifacts if a["family"] == "cross_feasibility"]
        if any(pos.startswith("R3-") for pos in requested):
            relevant += [a for a in artifacts if a["family"].startswith("R3/")]
        observed = {a["family"] for a in relevant}
        logical = set(observed)
        if "attempt" in observed and "termination" in observed:
            logical.add("run")
        if "native_binding" in observed and "attempt" in observed:
            logical.update(("case_manifest", "solver_footprint"))
        if "original_row_residuals" in observed:
            logical.add("residual")
        expected = set(entry["required_logical_exports"].split(";")) - {"NONE", ""}
        available = sorted(pos for pos in requested if linked[pos]["actual_attempts"])
        publication.append(dict(entry, actual_attempt_positions=";".join(available),
                                historically_reused_positions=";".join(pos for pos in requested
                                                                      if linked[pos]["historical_scope_reuse"]),
                                observed_source_families=";".join(sorted(observed)),
                                required_families_without_new_observed_source=";".join(sorted(expected-logical)),
                                recovered_source_positions=";".join(sorted(set(requested) & recovered.keys())),
                                no_new_or_reused_result_positions=";".join(
                                    pos for pos in requested
                                    if not linked[pos]["historical_scope_reuse"]
                                    and linked[pos]["run_status"] in ("NOT_EXECUTED", "RESERVED_NO_TERMINATION"))))
    out.mkdir()
    write(out / "position_status.csv", list(linked.values()))
    write(out / "attempt_ledger.csv", attempts, ("position",))
    write(out / "point_bound_ledger.csv", points, ("position",))
    write(out / "actual_case_manifest.csv", case_rows, ("position",))
    write(out / "solver_footprint.csv", footprint, ("position",))
    write(out / "artifact_custody.csv", artifacts)
    write(out / "publication_source_coverage.csv", publication)
    metadata = dict(production_root=str(root), freeze_sha256=sha(active_gate), registered=len(rows),
                    attempted=len(attempts), terminated=sum(bool(a["elapsed_solver_seconds"]) for a in attempts),
                    elapsed_solver_seconds=sum(a["elapsed_solver_seconds"] or 0 for a in attempts),
                    point_bound_records=len(points), scientific_acceptance="NOT_ASSERTED",
                    hashes={path.name: sha(path) for path in out.glob("*.csv")})
    (out / "snapshot.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(metadata))


if __name__ == "__main__":
    main()
