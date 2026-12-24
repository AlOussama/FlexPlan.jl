"""Bind completed no-solve D24 payloads to their candidate setting register."""

import argparse
import csv
import hashlib
import json
from pathlib import Path, PurePosixPath
import tarfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def mosek_task_content(path):
    def tree_hash(tree):
        payload = bytearray()
        order = sorted(tree, key=lambda key: key + (b"/" if isinstance(tree[key], dict) else b""))
        for key in order:
            entry = tree[key]
            mode, sha = (b"40000", tree_hash(entry)) if isinstance(entry, dict) else entry
            payload.extend(mode + b" " + key + b"\0" + sha)
        return hashlib.sha256(b"tree " + str(len(payload)).encode() + b"\0" + payload).digest()

    tree = {}
    with tarfile.open(path, "r:gz") as archive:
        for member in archive:
            parts = PurePosixPath(member.name).parts
            if not member.isfile() or not parts or any(part in ("/", "..") for part in parts):
                raise ValueError("Unexpected MOSEK task archive member")
            subtree = tree
            for part in parts[:-1]:
                subtree = subtree.setdefault(part.encode(), {})
            key = parts[-1].encode()
            if key in subtree:
                raise ValueError("Duplicate MOSEK task archive member")
            sha = hashlib.sha256(b"blob " + str(member.size).encode() + b"\0")
            with archive.extractfile(member) as data:
                for chunk in iter(lambda: data.read(1 << 20), b""):
                    sha.update(chunk)
            subtree[key] = (b"100755" if member.mode & 0o100 else b"100644", sha.digest())
    if not tree:
        raise ValueError("No native task archive members")
    return tree_hash(tree).hex()


def record(root, cell, settings_sha, runtime_sha):
    position = cell["position"]
    folder = root / position
    path = folder / "native_probe_receipt.json"
    failure = root / (position + "_failure.json")
    row = dict(position=position, settings_register_sha256=settings_sha, runtime_sha256=runtime_sha)
    if failure.is_file():
        detail = json.loads(failure.read_bytes())
        if detail["optimization_performed"] is not False or detail["position"] != position:
            raise ValueError(f"{position}: failed attempt identity differs")
        return dict(row, status="NATIVE_QUALIFICATION_FAILED", receipt_sha256=digest(failure))
    if not path.is_file():
        return dict(row, status="PENDING_NATIVE_READBACK")

    receipt = json.loads(path.read_bytes())
    if (
        receipt["optimization_performed"] is not False
        or receipt["native_settings"] != cell["production_solver_settings"]
        or receipt["objective_divisor"] != cell["objective_divisor"]
        or receipt["profile_sha256"] != cell["prior_build_profile_sha256"]
        or receipt["target"] != cell["target"]
        or receipt["scenario"] != cell["scenario"]
        or receipt["integer"] != cell["integer"]
        or receipt["alpha"] != (None if cell["target"] == "BASE" else cell["build_alpha"])
    ):
        raise ValueError(f"{position}: native receipt differs from registered settings and profile")
    artifact = folder / receipt["native_file"]
    if digest(artifact) != receipt["native_model_sha256"]:
        raise ValueError(f"{position}: raw native artifact does not match the receipt")
    if digest(folder / "native_columns.csv") != receipt["column_map_sha256"]:
        raise ValueError(f"{position}: original-to-native map does not match the receipt")

    row.update(
        backend=receipt["backend"],
        solver_version=receipt["solver_version"],
        receipt_sha256=digest(path),
        native_raw_sha256=receipt["native_model_sha256"],
        native_content_sha256=receipt["native_model_content_sha256"],
        column_map_sha256=receipt["column_map_sha256"],
        probe_source_sha256=receipt["probe_source_sha256"],
        profile_sha256=receipt["profile_sha256"],
        scenario_delta_sha256=receipt["scenario_delta_sha256"],
        scalar_rows=receipt["mapped_scalar_rows"],
        variables=receipt["mapped_original_variables"],
    )
    if receipt["backend"] == "gurobi":
        if receipt["reopened_binary64_equal"] is not True or row["native_content_sha256"] != row["native_raw_sha256"]:
            raise ValueError(f"{position}: native MPS reopen equality missing")
    elif receipt["backend"] == "mosek":
        if mosek_task_content(artifact) != row["native_content_sha256"]:
            raise ValueError(f"{position}: native archive member content differs from the receipt")
        proof_path = folder / "INDEPENDENT_COEFFICIENT_VERDICT.json"
        if not proof_path.is_file():
            return dict(row, status="PENDING_INDEPENDENT_PSD_READBACK")
        proof = json.loads(proof_path.read_bytes())
        if proof["status"] != "PASS" or proof["native_task_sha256"] != row["native_raw_sha256"]:
            raise ValueError(f"{position}: independent PSD proof does not bind the saved task")
        row.update(psd_proof_sha256=digest(proof_path), psd_blocks=proof["blocks"])
    else:
        raise ValueError(f"{position}: unknown native backend")
    return dict(row, status="PASS_SCOPED_NATIVE_TRANSPORT")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    settings = args.root / "candidate_native_settings.json"
    runtime = args.root / "loaded_libraries_observed_01.json"
    register = json.loads(settings.read_bytes())
    positions = [cell["position"] for cell in register["cells"]]
    if len(positions) != 23 or len(set(positions)) != 23:
        raise ValueError("Expected 23 distinct eligible D24 candidate slots")
    rows = [record(args.root, cell, digest(settings), digest(runtime)) for cell in register["cells"]]
    fields = ("position", "status", *sorted(set().union(*(set(row) for row in rows)) - {"position", "status"}))
    with args.output.open("x", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main()
