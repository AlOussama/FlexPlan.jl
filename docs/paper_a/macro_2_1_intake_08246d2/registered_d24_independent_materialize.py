"""Materialize the pinned D24 chronology with independently checked profile digests."""

import hashlib
import json
import shutil
import struct
import sys
from datetime import datetime, timedelta
from pathlib import Path


PARENT_SHA = "c03dfc3cd78d68e0aeb8fb6875a3875e71db5d2c2efd8d680ba1904f95a79cfe"
PARENT_PROFILE = "13a242fc5f3e2f8f651d6d0dec2ec8d5cb8fb41e8c543b2daf03beb7879c26c2"
REVIEW_PIN = "08246d200da195f04e0bf07805f7296d54fbf426"
WEEK = datetime(2013, 2, 18)
DAY = datetime(2013, 2, 23)
AXES = ("snapshot_ids", "snapshot_weights", "snapshot_elapsed_hours", "nw")
PROFILE_FIELDS = (
    "bus", "branch", "dcline", "switch", "link", "shunt", "gen", "load",
    "storage", "ne_storage", "baseMVA", "per_unit", "paper_a_block_units",
    "snapshot_id", "time_elapsed", "pypsa_snapshot_weight_objective",
    "operation_weight", "paper_a_temporal", "paper_a_cost_state",
    "paper_a_applied_weights", "paper_a_capex_scaled", "paper_a_currency_factor",
    "paper_a_investment_fraction_applied", "uc_gscr_block_cost_convention",
    "uc_gscr_block_cost_assumptions",
)
ROOT_FIELDS = PROFILE_FIELDS + (
    "snapshot_ids", "snapshot_weights", "snapshot_elapsed_hours",
    "paper_a_network", "paper_a_extension", "multinetwork",
    "investment_period_fraction", "paper_a_segment_identity", "paper_a_registered_d24",
)
UNIT_FIELDS = (
    "delta_t_h", "dispatch_weight", "event_weight", "scenario_probability",
    "representative_repetitions", "event_repetitions", "pypsa_objective_weight_diagnostic",
)


def profile_digest(data):
    """Independently encode the typed profile projection as a streaming SHA."""
    digest = hashlib.sha256(b"paper_a_profiles_v1:")

    def emit(value):
        kind = type(value)
        if kind is dict:
            digest.update(f"d{len(value)}:".encode())
            for key in sorted(value):
                emit(key)
                emit(value[key])
        elif kind is list:
            digest.update(f"a{len(value)}:".encode())
            for item in value:
                emit(item)
        elif kind is str:
            encoded = value.encode()
            digest.update(f"s{len(encoded)}:".encode())
            digest.update(encoded)
        elif kind is float:
            digest.update(b"b" + struct.pack(">d", value).hex().encode())
        elif kind is int:
            digest.update(f"i{value}:".encode())
        elif kind is bool:
            digest.update(b"t" if value else b"f")
        elif value is None:
            digest.update(b"n")
        else:
            raise TypeError(kind)

    payload = {key: data[key] for key in ROOT_FIELDS if key in data}
    fields = PROFILE_FIELDS + ("g_min", "ndgen")
    payload["nw"] = {
        i: {key: row[key] for key in fields if key in row}
        for i, row in data["nw"].items()
    }
    emit(payload)
    return digest.hexdigest()


def canonical_parent(path):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != PARENT_SHA:
        raise ValueError("Canonical KW08 parent raw digest differs")
    parent = json.loads(raw)
    if profile_digest(parent) != PARENT_PROFILE:
        raise ValueError("Canonical KW08 parent profile digest differs")
    if parent["multinetwork"] is not True or parent["baseMVA"] != 100:
        raise ValueError("Expected 100 MVA multinetwork")
    chronological_keys = [str(i) for i in range(1, 169)]
    temporal = parent["paper_a_temporal"]
    if len(temporal) != 168 or any(set(parent[key]) != set(chronological_keys) for key in AXES):
        raise ValueError("Incomplete KW08 axes")
    for i, (key, temporal_row) in enumerate(zip(chronological_keys, temporal)):
        timestamp = (WEEK + timedelta(hours=i)).isoformat(sep=" ")
        network = parent["nw"][key]
        agreement = (
            parent["snapshot_ids"][key] == network["snapshot_id"] == temporal_row["snapshot_id"] == timestamp
            and network["paper_a_temporal"] == temporal_row
            and all(temporal_row[field] == 1 for field in UNIT_FIELDS)
            and parent["snapshot_weights"][key] == parent["snapshot_elapsed_hours"][key] ==
                network["time_elapsed"] == network["operation_weight"] ==
                network["pypsa_snapshot_weight_objective"] == 1
            and network["baseMVA"] == parent["baseMVA"]
        )
        if not agreement:
            raise ValueError(f"KW08 chronology, base or temporal weights differ at {key}")
    return parent


def encode_json(data):
    return json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()


def main(parent_path, output_path):
    data = canonical_parent(parent_path)
    output_parent = output_path.parent.resolve(strict=True)
    if output_parent.drive.upper() != "E:":
        raise ValueError("The resolved output parent must be on E:")
    target = output_parent / output_path.name
    first = (DAY - WEEK).days * 24 + 1
    rows = range(first, first + 24)
    for key in AXES:
        old_axis = data[key]
        data[key] = {str(i): old_axis[str(row)] for i, row in enumerate(rows, 1)}
    data["paper_a_temporal"] = data["paper_a_temporal"][first-1:first+23]
    week = data["paper_a_extension"]["full37_specification"]["technical_week"]
    marker = {
        "schema": "paper_a_registered_d24_chronology_v1",
        "status": "PREPARED_CHRONOLOGY_ONLY_PRODUCTION_UNQUALIFIED",
        "review_commit": REVIEW_PIN,
        "parent_case_sha256": PARENT_SHA,
        "parent_profile_sha256": PARENT_PROFILE,
        "calendar_day": DAY.date().isoformat(),
        "parent_network_rows": list(rows),
        "source_first": week["source_first"] + rows[0] - 1,
        "source_last": week["source_first"] + rows[-1] - 1,
        "hours": len(rows),
        "annual_operation_factor": 8760 / len(rows),
        "annual_investment_factor": 1,
        "registered_wind_pv_quota_pct": 70,
    }
    data["paper_a_registered_d24"] = marker
    case_bytes = encode_json(data)
    child_profile = profile_digest(data)
    if profile_digest(json.loads(case_bytes)) != child_profile:
        raise ValueError("Child profile changed through serialization")
    receipt = {
        **marker,
        "case_sha256": hashlib.sha256(case_bytes).hexdigest(),
        "profile_sha256": child_profile,
        "case_bytes": len(case_bytes),
        "first_snapshot": data["snapshot_ids"]["1"],
        "last_snapshot": data["snapshot_ids"]["24"],
        "writer_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "writer": "registered_d24_independent_materialize.py",
    }
    if shutil.disk_usage(output_parent).free < len(case_bytes) + 65536:
        raise ValueError("Insufficient free space on E:")
    target.mkdir()
    (target / "case.json").write_bytes(case_bytes)
    (target / "receipt.json").write_bytes(encode_json(receipt))
    print(json.dumps(receipt))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: registered_d24_independent_materialize.py PARENT_CASE NEW_E_OUTPUT_DIRECTORY")
    main(Path(sys.argv[1]), Path(sys.argv[2]))
